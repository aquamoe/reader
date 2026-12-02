import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../local_platform.dart';
import 'book_source_cookie_jar.dart';

class BookSourceVerificationRequiredException extends FormatException {
  const BookSourceVerificationRequiredException({
    required this.url,
    required this.statusCode,
    required String message,
  }) : super(message);

  final String url;
  final int statusCode;
}

class ParsedLegadoUrl {
  const ParsedLegadoUrl({
    required this.url,
    this.method = 'GET',
    this.body,
    this.headers = const {},
    this.charset,
    this.rawOptions,
  });

  final String url;
  final String method;
  final String? body;
  final Map<String, String> headers;
  final String? charset;
  final String? rawOptions;

  static ParsedLegadoUrl parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const ParsedLegadoUrl(url: '');
    }
    for (final match in RegExp(r',\s*\{').allMatches(trimmed)) {
      final commaIdx = match.start;
      final braceIdx = trimmed.indexOf('{', commaIdx);
      if (braceIdx < 0) continue;
      final candidate = trimmed.substring(braceIdx).trim();
      final options = _tryDecodeOptionsJson(candidate);
      if (options != null) {
        final rawHeaders = options['headers'];
        final headers = <String, String>{};
        if (rawHeaders is Map) {
          for (final entry in rawHeaders.entries) {
            if (entry.key != null && entry.value != null) {
              headers[entry.key.toString().trim()] = entry.value
                  .toString()
                  .trim();
            }
          }
        }
        final method =
            (options['method']?.toString().trim().toUpperCase() ?? 'GET') ==
                'POST'
            ? 'POST'
            : 'GET';
        final body = options['body'] is Map || options['body'] is List
            ? jsonEncode(options['body'])
            : options['body']?.toString();
        final charset = options['charset']?.toString().trim();
        return ParsedLegadoUrl(
          url: trimmed.substring(0, commaIdx).trim(),
          method: method,
          body: body,
          headers: headers,
          charset: charset == null || charset.isEmpty ? null : charset,
          rawOptions: candidate,
        );
      }
    }
    return ParsedLegadoUrl(url: trimmed);
  }

  static Map<String, Object?>? _tryDecodeOptionsJson(String candidate) {
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            entry.key.toString(): entry.value,
        };
      }
    } on FormatException {
      // Try cleaning JS-style single quotes and trailing commas.
      try {
        var cleaned = candidate
            .replaceAll(RegExp(r"'([^'\\]*(?:\\.[^'\\]*)*)'"), r'"$1"')
            .replaceAll(RegExp(r',\s*([}\]])'), r'$1');
        cleaned = cleaned.replaceAllMapped(
          RegExp(r'([{,]\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:'),
          (m) => '${m.group(1)}"${m.group(2)}":',
        );
        final decoded = jsonDecode(cleaned);
        if (decoded is Map) {
          return {
            for (final entry in decoded.entries)
              entry.key.toString(): entry.value,
          };
        }
      } on FormatException {
        return null;
      }
    }
    return null;
  }
}

class BookSourceHttpResponse {
  const BookSourceHttpResponse({
    required this.url,
    required this.statusCode,
    required this.body,
    required this.headers,
  });

  final String url;
  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

class BookSourceHttp {
  BookSourceHttp({HttpClient? client, this.cookieJar})
    : _client =
          client ??
          (HttpClient()
            ..connectionTimeout = const Duration(seconds: 15)
            ..autoUncompress = true);

  static const defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';
  static const maxResponseBytes = 8 * 1024 * 1024;
  static const maxRedirects = 5;

  final HttpClient _client;
  final BookSourceCookieJar? cookieJar;
  final Map<String, Future<void>> _throttleQueue = {};
  final Map<String, DateTime> _lastRequestAt = {};

  Future<void> _throttle(String? key, String? concurrentRate) async {
    final rate = concurrentRate?.trim() ?? '';
    if (key == null || key.isEmpty || rate.isEmpty) return;
    int intervalMs = 0;
    if (rate.contains('/')) {
      final parts = rate.split('/');
      final count = int.tryParse(parts[0].trim()) ?? 0;
      final windowMs = int.tryParse(parts[1].trim()) ?? 0;
      if (count > 0 && windowMs > 0) {
        intervalMs = (windowMs / count).ceil();
      }
    } else {
      intervalMs = int.tryParse(rate) ?? 0;
    }
    if (intervalMs <= 0) return;
    if (intervalMs > 10000) intervalMs = 10000;

    final previous = _throttleQueue[key] ?? Future.value();
    final completer = Completer<void>();
    _throttleQueue[key] = completer.future;
    try {
      await previous;
      final last = _lastRequestAt[key];
      if (last != null) {
        final elapsed = DateTime.now().difference(last).inMilliseconds;
        if (elapsed < intervalMs) {
          await Future<void>.delayed(Duration(milliseconds: intervalMs - elapsed));
        }
      }
      _lastRequestAt[key] = DateTime.now();
    } finally {
      completer.complete();
    }
  }

  static String resolveUrl(String baseUrl, String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    final parsed = ParsedLegadoUrl.parse(trimmed);
    final target = parsed.url;
    if (target.isEmpty) return '';
    if (target.startsWith('javascript:') || target.startsWith('data:')) {
      return '';
    }
    var resolved = target;
    if (baseUrl.trim().isNotEmpty) {
      final base = Uri.tryParse(baseUrl.trim());
      if (base != null && base.hasScheme) {
        if (target.startsWith('//')) {
          resolved = '${base.scheme}:$target';
        } else {
          final uri = Uri.tryParse(target);
          if (uri != null && uri.hasScheme) {
            resolved = target;
          } else {
            try {
              resolved = base.resolve(target).toString();
            } on FormatException {
              resolved = target;
            }
          }
        }
      }
    }
    return parsed.rawOptions == null
        ? resolved
        : '$resolved,${parsed.rawOptions}';
  }

  static Future<String> encodeKeyword(String value, String? charset) async {
    final lower = charset?.trim().toLowerCase() ?? '';
    if (lower == 'gbk' ||
        lower == 'gb2312' ||
        lower == 'gb18030' ||
        lower == 'big5' ||
        lower == 'big5-hkscs') {
      final encodedBytes = await LocalPlatform.encodeTextBytes(
        value,
        charset: charset!,
      );
      if (encodedBytes != null) {
        final buffer = StringBuffer();
        for (final byte in encodedBytes) {
          if ((byte >= 0x30 && byte <= 0x39) ||
              (byte >= 0x41 && byte <= 0x5A) ||
              (byte >= 0x61 && byte <= 0x7A) ||
              byte == 0x2D ||
              byte == 0x5F ||
              byte == 0x2E ||
              byte == 0x7E) {
            buffer.writeCharCode(byte);
          } else if (byte == 0x20) {
            buffer.write('+');
          } else {
            buffer.write(
              '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
            );
          }
        }
        return buffer.toString();
      }
    }
    return Uri.encodeQueryComponent(value);
  }

  static Future<String> renderTemplate(
    String input, {
    String? key,
    int page = 1,
    String? charset,
    bool jsonBody = false,
  }) async {
    var result = input;
    if (key != null) {
      final replacement = jsonBody
          ? _escapeJsonContent(key)
          : await encodeKeyword(key, charset);
      result = result
          .replaceAll('{{key}}', replacement)
          .replaceAll('searchKey', replacement);
    }
    final pageText = '$page';
    final prevText = '${page > 1 ? page - 1 : 1}';
    final nextText = '${page + 1}';
    result = result
        .replaceAll('{{page}}', pageText)
        .replaceAll('{{page-1}}', prevText)
        .replaceAll('{{page+1}}', nextText)
        .replaceAll('searchPage', pageText);
    return result;
  }

  static String _escapeJsonContent(String value) {
    final encoded = jsonEncode(value);
    return encoded.length >= 2
        ? encoded.substring(1, encoded.length - 1)
        : encoded;
  }

  Future<BookSourceHttpResponse> request(
    String rawUrl, {
    required String baseUrl,
    Map<String, String> sourceHeaders = const {},
    String? key,
    int page = 1,
    String? throttleKey,
    String? concurrentRate,
  }) async {
    await _throttle(throttleKey, concurrentRate);
    final parsed = ParsedLegadoUrl.parse(rawUrl);
    if (parsed.url.isEmpty) {
      throw const FormatException('请求地址为空');
    }
    final renderedPath = await renderTemplate(
      parsed.url,
      key: key,
      page: page,
      charset: parsed.charset,
    );
    final resolved = resolveUrl(baseUrl, renderedPath);
    final cleanUrl = ParsedLegadoUrl.parse(resolved).url;
    final uri = Uri.tryParse(cleanUrl);
    if (uri == null || !['http', 'https'].contains(uri.scheme.toLowerCase())) {
      throw FormatException('无效的请求地址: $cleanUrl');
    }

    await cookieJar?.load();
    final savedUa = cookieJar?.userAgentFor(uri);
    final mergedHeaders = <String, String>{
      'User-Agent': savedUa ?? defaultUserAgent,
      'Accept':
          'text/html,application/xhtml+xml,application/xml,application/json,*/*;q=0.8',
      ...sourceHeaders,
      ...parsed.headers,
    };
    if (savedUa != null && savedUa.isNotEmpty) {
      _removeHeaderIgnoreCase(mergedHeaders, 'user-agent');
      mergedHeaders['User-Agent'] = savedUa;
    }

    String? bodyText;
    if (parsed.method == 'POST' && parsed.body != null) {
      final isJsonBody = parsed.body!.trimLeft().startsWith('{') ||
          parsed.body!.trimLeft().startsWith('[');
      bodyText = await renderTemplate(
        parsed.body!,
        key: key,
        page: page,
        charset: parsed.charset,
        jsonBody: isJsonBody,
      );
      final hasContentType = mergedHeaders.keys.any(
        (k) => k.toLowerCase() == 'content-type',
      );
      if (!hasContentType) {
        mergedHeaders['Content-Type'] = isJsonBody
            ? 'application/json; charset=${parsed.charset ?? 'utf-8'}'
            : 'application/x-www-form-urlencoded; charset=${parsed.charset ?? 'utf-8'}';
      }
    }

    final result = await _sendWithRedirects(
      uri: uri,
      method: parsed.method,
      headers: mergedHeaders,
      body: bodyText,
      charset: parsed.charset,
    );

    final text = await _decodeResponseBytes(
      result.bytes,
      explicitCharset: parsed.charset,
      contentTypeHeader: result.headers['content-type'],
    );
    if (result.statusCode == 403 ||
        result.statusCode == 429 ||
        result.statusCode == 503) {
      throw BookSourceVerificationRequiredException(
        url: result.finalUri.toString(),
        statusCode: result.statusCode,
        message:
            '站点触发安全验证或验证码（HTTP ${result.statusCode}），请点击「网页验证」在内置浏览器中手动完成后重试',
      );
    }
    if (result.statusCode >= 400) {
      throw FormatException('站点请求失败（HTTP ${result.statusCode}）');
    }
    if (_looksLikeVerificationGate(text)) {
      throw BookSourceVerificationRequiredException(
        url: result.finalUri.toString(),
        statusCode: result.statusCode,
        message: '检测到站点验证码或人机验证页面，请点击「网页验证」在内置浏览器中手动完成后重试',
      );
    }
    return BookSourceHttpResponse(
      url: result.finalUri.toString(),
      statusCode: result.statusCode,
      body: text,
      headers: result.headers,
    );
  }

  Future<Uint8List> fetchBytes(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final clean = ParsedLegadoUrl.parse(url).url;
    final uri = Uri.tryParse(clean);
    if (uri == null || !['http', 'https'].contains(uri.scheme.toLowerCase())) {
      throw FormatException('无效的图片地址: $clean');
    }
    await cookieJar?.load();
    final savedUa = cookieJar?.userAgentFor(uri);
    final mergedHeaders = <String, String>{
      'User-Agent': savedUa ?? defaultUserAgent,
      'Accept': 'image/*,*/*;q=0.8',
      ...headers,
    };
    if (savedUa != null && savedUa.isNotEmpty) {
      _removeHeaderIgnoreCase(mergedHeaders, 'user-agent');
      mergedHeaders['User-Agent'] = savedUa;
    }
    final result = await _sendWithRedirects(
      uri: uri,
      method: 'GET',
      headers: mergedHeaders,
    );
    if (result.statusCode >= 400 || result.bytes.isEmpty) {
      throw FormatException('图片加载失败（HTTP ${result.statusCode}）');
    }
    return result.bytes;
  }

  Future<
    ({
      Uri finalUri,
      int statusCode,
      Uint8List bytes,
      Map<String, String> headers,
    })
  >
  _sendWithRedirects({
    required Uri uri,
    required String method,
    required Map<String, String> headers,
    String? body,
    String? charset,
  }) async {
    var currentUri = uri;
    var currentMethod = method;
    var currentBody = body;

    for (var hop = 0; hop <= maxRedirects; hop++) {
      try {
        final request = await _client
            .openUrl(currentMethod, currentUri)
            .timeout(const Duration(seconds: 15));
        request.followRedirects = false;
        final hopHeaders = Map<String, String>.from(headers);
        final jarCookie = cookieJar?.cookieHeaderFor(currentUri) ?? '';
        if (jarCookie.isNotEmpty) {
          final existingKey = hopHeaders.keys
              .where((k) => k.toLowerCase() == 'cookie')
              .firstOrNull;
          final existingVal = existingKey != null ? hopHeaders[existingKey]! : '';
          if (existingKey != null) hopHeaders.remove(existingKey);
          hopHeaders['Cookie'] = BookSourceCookieJar.mergeCookieHeaders(
            existingVal,
            jarCookie,
          );
        }
        hopHeaders.forEach((key, value) {
          if (key.trim().isNotEmpty) {
            request.headers.set(key.trim(), value);
          }
        });
        if (currentMethod == 'POST' && currentBody != null) {
          final encoded = await _encodeBody(currentBody, charset);
          request.add(encoded);
        }
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        final setCookies = response.headers[HttpHeaders.setCookieHeader];
        if (setCookies != null && setCookies.isNotEmpty && cookieJar != null) {
          await cookieJar!.captureResponseCookies(currentUri, setCookies);
        }
        if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
          await response.drain<void>();
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location == null || location.trim().isEmpty) {
            throw FormatException('重定向地址为空（HTTP ${response.statusCode}）');
          }
          currentUri = currentUri.resolve(location.trim());
          if (response.statusCode == 301 ||
              response.statusCode == 302 ||
              response.statusCode == 303) {
            currentMethod = 'GET';
            currentBody = null;
          }
          continue;
        }
        final bytes = await _readBoundedBytes(response);
        final responseHeaders = <String, String>{};
        response.headers.forEach((name, values) {
          if (values.isNotEmpty) {
            responseHeaders[name.toLowerCase()] = values.join(', ');
          }
        });
        return (
          finalUri: currentUri,
          statusCode: response.statusCode,
          bytes: bytes,
          headers: responseHeaders,
        );
      } on TimeoutException {
        throw const FormatException('请求超时，请检查网络或书源地址');
      } on SocketException catch (error) {
        throw FormatException('网络连接失败：${error.message}');
      } on HandshakeException {
        throw const FormatException('HTTPS 证书校验失败');
      } on HttpException catch (error) {
        throw FormatException('HTTP 请求异常：${error.message}');
      }
    }
    throw const FormatException('重定向次数过多');
  }

  static void _removeHeaderIgnoreCase(Map<String, String> headers, String name) {
    final target = name.toLowerCase();
    headers.removeWhere((k, _) => k.toLowerCase() == target);
  }

  static bool _looksLikeVerificationGate(String body) {
    if (body.isEmpty || body.length > 90000) return false;
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) return false;
    final lower = body.toLowerCase();
    if (!lower.contains('<html') && !lower.contains('<title')) return false;

    final titleMatch = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(lower);
    final title = titleMatch?.group(1) ?? '';
    const titleSignals = [
      'just a moment',
      'attention required',
      'access denied',
      'ddos-guard',
      'security check',
      '人机验证',
      '安全验证',
      '滑动验证',
      '请输入验证码',
      '访问验证',
    ];
    for (final signal in titleSignals) {
      if (title.contains(signal)) return true;
    }

    const challengeSignals = [
      'cf-browser-verification',
      'challenge-platform',
      'challenges.cloudflare.com/turnstile',
      'g-recaptcha',
      'h-captcha',
      'geetest_challenge',
      '_cf_chl_opt',
    ];
    final hasChallengeMarker = challengeSignals.any(lower.contains);
    if (hasChallengeMarker && !lower.contains('</p>')) {
      return true;
    }
    return false;
  }

  Future<List<int>> _encodeBody(String body, String? charset) async {
    final lower = charset?.trim().toLowerCase() ?? '';
    if (lower == 'gbk' ||
        lower == 'gb2312' ||
        lower == 'gb18030' ||
        lower == 'big5' ||
        lower == 'big5-hkscs') {
      final bytes = await LocalPlatform.encodeTextBytes(
        body,
        charset: charset!,
      );
      if (bytes != null) return bytes;
    }
    return utf8.encode(body);
  }

  Future<Uint8List> _readBoundedBytes(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 25))) {
      if (builder.length + chunk.length > maxResponseBytes) {
        throw const FormatException('响应体超过 8 MiB 限制');
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<String> _decodeResponseBytes(
    Uint8List bytes, {
    String? explicitCharset,
    String? contentTypeHeader,
  }) async {
    if (bytes.isEmpty) return '';
    final detectedCharset =
        _normalizeCharsetName(explicitCharset) ??
        _charsetFromContentType(contentTypeHeader) ??
        _charsetFromHtmlMeta(bytes);

    if (detectedCharset == 'UTF-8') {
      try {
        return _stripBom(utf8.decode(bytes));
      } on FormatException {
        // Fall through to platform/malformed fallback.
      }
    } else if (detectedCharset != null) {
      final decoded = await LocalPlatform.decodeTextBytes(
        bytes,
        charset: detectedCharset,
      );
      if (decoded != null) return _stripBom(decoded);
      if (detectedCharset == 'ISO-8859-1') {
        return _stripBom(latin1.decode(bytes));
      }
    }

    try {
      return _stripBom(utf8.decode(bytes));
    } on FormatException {
      final platformDecoded = await LocalPlatform.decodeTextBytes(
        bytes,
        charset: 'auto',
      );
      if (platformDecoded != null) return _stripBom(platformDecoded);
      return _stripBom(utf8.decode(bytes, allowMalformed: true));
    }
  }

  static String _stripBom(String text) =>
      text.startsWith('\uFEFF') ? text.substring(1) : text;

  static String? _charsetFromContentType(String? header) {
    if (header == null || header.isEmpty) return null;
    final match = RegExp(
      r'charset\s*=\s*"?([A-Za-z0-9._-]+)"?',
      caseSensitive: false,
    ).firstMatch(header);
    return _normalizeCharsetName(match?.group(1));
  }

  static String? _charsetFromHtmlMeta(Uint8List bytes) {
    final sampleLen = bytes.length < 4096 ? bytes.length : 4096;
    final head = latin1.decode(bytes.sublist(0, sampleLen), allowInvalid: true);
    final match = RegExp(
      r'''<meta[^>]+charset\s*=\s*["']?\s*([A-Za-z0-9._-]+)''',
      caseSensitive: false,
    ).firstMatch(head);
    return _normalizeCharsetName(match?.group(1));
  }

  static String? _normalizeCharsetName(String? raw) {
    final lower = raw?.trim().toLowerCase();
    if (lower == null || lower.isEmpty) return null;
    return switch (lower) {
      'utf-8' || 'utf8' => 'UTF-8',
      'gbk' || 'gb2312' || 'gb18030' || 'gb_2312-80' => 'GB18030',
      'big5' || 'big5-hkscs' => 'Big5',
      'utf-16le' || 'utf16le' => 'UTF-16LE',
      'utf-16be' || 'utf16be' => 'UTF-16BE',
      'iso-8859-1' || 'latin1' => 'ISO-8859-1',
      _ => raw!.trim(),
    };
  }
}
