import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class HostCookieRecord {
  const HostCookieRecord({this.cookies = const {}, this.userAgent});

  final Map<String, String> cookies;
  final String? userAgent;

  HostCookieRecord copyWith({
    Map<String, String>? cookies,
    String? userAgent,
    bool clearUserAgent = false,
  }) => HostCookieRecord(
    cookies: cookies ?? this.cookies,
    userAgent: clearUserAgent ? null : (userAgent ?? this.userAgent),
  );

  Map<String, Object?> toJson() => {
    if (cookies.isNotEmpty) 'cookies': cookies,
    if (userAgent != null && userAgent!.isNotEmpty) 'userAgent': userAgent,
  };

  factory HostCookieRecord.fromJson(Map<String, dynamic> json) {
    final rawCookies = json['cookies'];
    final parsed = <String, String>{};
    if (rawCookies is Map) {
      for (final entry in rawCookies.entries) {
        final k = entry.key?.toString().trim() ?? '';
        final v = entry.value?.toString() ?? '';
        if (k.isNotEmpty) parsed[k] = v;
      }
    }
    final ua = json['userAgent']?.toString().trim();
    return HostCookieRecord(
      cookies: parsed,
      userAgent: ua == null || ua.isEmpty ? null : ua,
    );
  }
}

class BookSourceCookieJar extends ChangeNotifier {
  BookSourceCookieJar(this.file);

  final File file;
  final Map<String, HostCookieRecord> _hosts = {};
  Future<void> _writes = Future.value();
  Future<void>? _loading;
  bool _loaded = false;
  bool _disposed = false;

  bool get loaded => _loaded;

  static Future<BookSourceCookieJar> forApp() async {
    final support = await getApplicationSupportDirectory();
    return BookSourceCookieJar(
      File('${support.path}/custom-source-cookies-v1.json'),
    );
  }

  static String? _hostOf(String url) {
    final uri = Uri.tryParse(url.trim());
    final host = uri?.host.trim().toLowerCase();
    if (host == null || host.isEmpty) return null;
    return host;
  }

  static List<String> _lookupHosts(String host) {
    final lower = host.trim().toLowerCase();
    if (lower.isEmpty) return const [];
    final parts = lower.split('.');
    if (parts.length <= 2) return [lower];
    // Parent domain first so more specific exact host overrides it.
    final parent = parts.sublist(parts.length - 2).join('.');
    return [parent, lower];
  }

  Future<void> load() {
    if (_loading != null) return _loading!;
    final pending = _serialize(_readFromDisk);
    _loading = pending;
    return pending.catchError((Object error, StackTrace stack) {
      _loading = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _readFromDisk() async {
    if (!await file.exists()) {
      _loaded = true;
      return;
    }
    try {
      final len = await file.length();
      if (len == 0 || len > 4 * 1024 * 1024) {
        _loaded = true;
        return;
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['hosts'] is Map) {
        _hosts.clear();
        for (final entry in (decoded['hosts'] as Map).entries) {
          final host = entry.key?.toString().trim().toLowerCase() ?? '';
          if (host.isEmpty || entry.value is! Map) continue;
          final rec = HostCookieRecord.fromJson({
            for (final e in (entry.value as Map).entries)
              e.key.toString(): e.value,
          });
          if (rec.cookies.isNotEmpty || rec.userAgent != null) {
            _hosts[host] = rec;
          }
        }
      }
    } on FileSystemException {
      // Keep empty state on read failure.
    } on FormatException {
      // Keep empty state on corrupted JSON.
    }
    _loaded = true;
    _changed();
  }

  String cookieHeaderFor(Uri uri) {
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty) return '';
    final merged = <String, String>{};
    for (final candidate in _lookupHosts(host)) {
      final rec = _hosts[candidate];
      if (rec != null) merged.addAll(rec.cookies);
    }
    if (merged.isEmpty) return '';
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  String? userAgentFor(Uri uri) {
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty) return null;
    for (final candidate in _lookupHosts(host).reversed) {
      final ua = _hosts[candidate]?.userAgent;
      if (ua != null && ua.isNotEmpty) return ua;
    }
    return null;
  }

  bool hasCookiesFor(String url) {
    final host = _hostOf(url);
    if (host == null) return false;
    for (final candidate in _lookupHosts(host)) {
      final rec = _hosts[candidate];
      if (rec != null && rec.cookies.isNotEmpty) return true;
    }
    return false;
  }

  String cookieStringForUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.host.isEmpty) return '';
    return cookieHeaderFor(uri);
  }

  static Map<String, String> parseCookieHeader(String cookieHeader) {
    final map = <String, String>{};
    for (final part in cookieHeader.split(';')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final name = trimmed.substring(0, eq).trim();
      final value = trimmed.substring(eq + 1).trim();
      if (name.isNotEmpty) {
        map[name] = value;
      }
    }
    return map;
  }

  static String mergeCookieHeaders(String first, String second) {
    final merged = <String, String>{
      ...parseCookieHeader(first),
      ...parseCookieHeader(second),
    };
    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> saveCookieHeader(
    String url,
    String cookieHeader, {
    String? userAgent,
    bool replaceCookies = false,
  }) async {
    await load();
    final host = _hostOf(url);
    if (host == null) return;
    final parsed = parseCookieHeader(cookieHeader);
    final existing = _hosts[host] ?? const HostCookieRecord();
    final nextCookies = replaceCookies
        ? parsed
        : {...existing.cookies, ...parsed};
    final nextUa = userAgent != null && userAgent.trim().isNotEmpty
        ? userAgent.trim()
        : existing.userAgent;

    if (nextCookies.isEmpty && (nextUa == null || nextUa.isEmpty)) {
      if (_hosts.remove(host) != null) {
        await _persist();
        _changed();
      }
      return;
    }

    _hosts[host] = HostCookieRecord(
      cookies: nextCookies,
      userAgent: nextUa,
    );
    await _persist();
    _changed();
  }

  Future<void> captureResponseCookies(
    Uri uri,
    List<String> setCookieHeaders,
  ) async {
    if (setCookieHeaders.isEmpty) return;
    await load();
    final requestHost = uri.host.trim().toLowerCase();
    if (requestHost.isEmpty) return;
    var mutated = false;

    for (final rawHeader in setCookieHeaders) {
      final segments = rawHeader.split(';');
      if (segments.isEmpty) continue;
      final pair = segments.first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      final value = pair.substring(eq + 1).trim();
      if (name.isEmpty) continue;

      var targetHost = requestHost;
      var removeCookie = false;
      for (final attr in segments.skip(1)) {
        final trimmed = attr.trim();
        final attrEq = trimmed.indexOf('=');
        if (attrEq <= 0) continue;
        final attrName = trimmed.substring(0, attrEq).trim().toLowerCase();
        final attrVal = trimmed.substring(attrEq + 1).trim();
        if (attrName == 'domain') {
          var domain = attrVal.toLowerCase();
          if (domain.startsWith('.')) domain = domain.substring(1);
          if (domain.isNotEmpty &&
              (requestHost == domain || requestHost.endsWith('.$domain'))) {
            targetHost = domain;
          }
        } else if (attrName == 'max-age') {
          final seconds = int.tryParse(attrVal);
          if (seconds != null && seconds <= 0) removeCookie = true;
        }
      }

      final existing = _hosts[targetHost] ?? const HostCookieRecord();
      final nextCookies = Map<String, String>.from(existing.cookies);
      if (removeCookie || value == 'deleted') {
        if (nextCookies.remove(name) != null) mutated = true;
      } else if (nextCookies[name] != value) {
        nextCookies[name] = value;
        mutated = true;
      }
      if (nextCookies.isEmpty && existing.userAgent == null) {
        _hosts.remove(targetHost);
      } else {
        _hosts[targetHost] = existing.copyWith(cookies: nextCookies);
      }
    }

    if (mutated) {
      await _persist();
      _changed();
    }
  }

  Future<void> clearFor(String url) async {
    await load();
    final host = _hostOf(url);
    if (host == null) return;
    var changed = false;
    for (final candidate in _lookupHosts(host)) {
      if (_hosts.remove(candidate) != null) changed = true;
    }
    if (!changed) return;
    await _persist();
    _changed();
  }

  Future<void> clearAll() async {
    await load();
    if (_hosts.isEmpty) return;
    _hosts.clear();
    await _persist();
    _changed();
  }

  Future<void> _persist() {
    final payload = jsonEncode({
      'version': 1,
      'hosts': {
        for (final entry in _hosts.entries) entry.key: entry.value.toJson(),
      },
    });
    return _serialize(() async {
      await _atomicWrite(file, utf8.encode(payload));
    });
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _atomicWrite(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.part');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
