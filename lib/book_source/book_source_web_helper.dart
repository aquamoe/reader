import 'package:flutter/material.dart';

import '../app_ui.dart';
import '../local_platform.dart';
import 'book_source_cookie_jar.dart';
import 'book_source_http.dart';
import 'book_source_model.dart';
import 'book_source_store.dart';
import 'rss_source_store.dart';

Future<({WebViewSessionResult? session, String? importMessage})>
openSourceWebViewAndPersist({
  required String url,
  required String title,
  Map<String, String> headers = const {},
  BookSourceCookieJar? cookieJar,
  BookSourceStore? bookStore,
  RssSourceStore? rssStore,
  BookSourceHttp? http,
  String mode = 'verify',
}) async {
  await cookieJar?.load();
  final initialCookie = cookieJar?.cookieStringForUrl(url);
  final session = await LocalPlatform.openWebView(
    url: url,
    title: title,
    headers: headers,
    initialCookie: initialCookie != null && initialCookie.isNotEmpty
        ? initialCookie
        : null,
    mode: mode,
  );
  if (session == null) {
    return (session: null, importMessage: null);
  }
  final cookieTargetUrl =
      session.finalUrl.trim().isNotEmpty ? session.finalUrl.trim() : url;
  if (cookieJar != null) {
    await cookieJar.saveCookieHeader(
      url,
      session.cookies,
      userAgent: session.userAgent,
      replaceCookies: session.cookies.trim().isNotEmpty,
    );
    if (cookieTargetUrl != url) {
      await cookieJar.saveCookieHeader(
        cookieTargetUrl,
        session.cookies,
        userAgent: session.userAgent,
        replaceCookies: session.cookies.trim().isNotEmpty,
      );
    }
  }

  String? importMessage;
  final imported = session.importedUrl?.trim();
  if (imported != null && imported.isNotEmpty) {
    try {
      importMessage = await importLegadoLinkOrUrl(
        imported,
        bookStore: bookStore,
        rssStore: rssStore,
        http: http,
      );
    } catch (error) {
      importMessage =
          '导入链接失败：${error is FormatException ? error.message : error}';
    }
  }
  return (session: session, importMessage: importMessage);
}

Future<String> importLegadoLinkOrUrl(
  String rawUrl, {
  BookSourceStore? bookStore,
  RssSourceStore? rssStore,
  BookSourceHttp? http,
  bool preferRss = false,
}) async {
  var target = rawUrl.trim();
  if (target.startsWith('{') || target.startsWith('[')) {
    final kind = detectLegadoJsonKind(target);
    if (kind == 'rssSource' && rssStore != null) {
      final res = await rssStore.importJson(target);
      return '已导入订阅源：新增 ${res.added}，更新 ${res.updated}'
          '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}';
    }
    if (bookStore != null) {
      final res = await bookStore.importJson(target);
      return '已导入书源：新增 ${res.added}，更新 ${res.updated}'
          '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}';
    }
    if (rssStore != null) {
      final res = await rssStore.importJson(target);
      return '已导入订阅源：新增 ${res.added}，更新 ${res.updated}'
          '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}';
    }
  }
  var kind = 'auto';
  final unwrapped = unwrapLegadoImportUrl(target);
  if (unwrapped != null) {
    kind = unwrapped.kind;
    target = unwrapped.url;
  }
  if (!target.startsWith('http://') && !target.startsWith('https://')) {
    throw const FormatException('请输入以 http:// 或 https:// 开头的链接，或 legado:// 导入链接');
  }

  final client = http ?? BookSourceHttp();
  final response = await client.request(target, baseUrl: target);
  final detected = detectLegadoJsonKind(response.body);
  final useRss = switch (detected) {
    'rssSource' => true,
    'bookSource' => false,
    _ => kind == 'rssSource' || (kind == 'auto' && preferRss),
  };

  if (useRss && rssStore != null) {
    final res = await rssStore.importJson(response.body);
    return '已导入订阅源：新增 ${res.added}，更新 ${res.updated}'
        '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}';
  }
  if (bookStore != null) {
    final res = await bookStore.importJson(response.body);
    return '已导入书源：新增 ${res.added}，更新 ${res.updated}'
        '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}';
  }
  if (rssStore != null) {
    final res = await rssStore.importJson(response.body);
    return '已导入订阅源：新增 ${res.added}，更新 ${res.updated}'
        '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}';
  }
  throw const FormatException('未找到可用的导入目标存储');
}

Future<void> showSourceCookieSheet(
  BuildContext context, {
  required String sourceName,
  required String targetUrl,
  Map<String, String> headers = const {},
  required BookSourceCookieJar cookieJar,
  BookSourceStore? bookStore,
  RssSourceStore? rssStore,
  BookSourceHttp? http,
  bool reduceMotion = false,
}) async {
  await cookieJar.load();
  if (!context.mounted) return;
  await showJellySheet<void>(
    context: context,
    reduceMotion: reduceMotion,
    maxWidth: 520,
    builder: (sheet) => _SourceCookieSheet(
      sourceName: sourceName,
      targetUrl: targetUrl,
      headers: headers,
      cookieJar: cookieJar,
      bookStore: bookStore,
      rssStore: rssStore,
      http: http,
    ),
  );
}

class _SourceCookieSheet extends StatefulWidget {
  const _SourceCookieSheet({
    required this.sourceName,
    required this.targetUrl,
    required this.headers,
    required this.cookieJar,
    this.bookStore,
    this.rssStore,
    this.http,
  });

  final String sourceName;
  final String targetUrl;
  final Map<String, String> headers;
  final BookSourceCookieJar cookieJar;
  final BookSourceStore? bookStore;
  final RssSourceStore? rssStore;
  final BookSourceHttp? http;

  @override
  State<_SourceCookieSheet> createState() => _SourceCookieSheetState();
}

class _SourceCookieSheetState extends State<_SourceCookieSheet> {
  late final TextEditingController _cookieController;
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _cookieController = TextEditingController(
      text: widget.cookieJar.cookieStringForUrl(widget.targetUrl),
    );
  }

  @override
  void dispose() {
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _openBrowser() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final result = await openSourceWebViewAndPersist(
        url: widget.targetUrl,
        title: '验证 / 登录 · ${widget.sourceName}',
        headers: widget.headers,
        cookieJar: widget.cookieJar,
        bookStore: widget.bookStore,
        rssStore: widget.rssStore,
        http: widget.http,
      );
      if (!mounted) return;
      final session = result.session;
      if (session == null) {
        setState(() {
          _busy = false;
          _status = LocalPlatform.android
              ? '已取消网页验证'
              : '当前平台不支持内置 WebView，请手动粘贴 Cookie';
        });
        return;
      }
      _cookieController.text =
          widget.cookieJar.cookieStringForUrl(widget.targetUrl);
      setState(() {
        _busy = false;
        _status = result.importMessage ??
            (session.cookies.isEmpty
                ? '已完成网页访问（未检测到新的 Cookie）'
                : '已保存网页验证 Cookie 与浏览器标识');
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '打开内置浏览器失败：$error';
        });
      }
    }
  }

  Future<void> _saveManual() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.cookieJar.saveCookieHeader(
      widget.targetUrl,
      _cookieController.text,
      replaceCookies: true,
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _status = '已保存手动 Cookie';
      });
    }
  }

  Future<void> _clearCookies() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.cookieJar.clearFor(widget.targetUrl);
    _cookieController.clear();
    if (mounted) {
      setState(() {
        _busy = false;
        _status = '已清除该域名保存的 Cookie 与 UA';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppText(
              '验证与 Cookie · ${widget.sourceName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            ArchiveCode(widget.targetUrl),
            const SizedBox(height: 12),
            AppText(
              '遇到验证码、Cloudflare 盾或需登录的站点时，可打开内置浏览器完成验证；验证通过后的 Cookie 与 User-Agent 会自动同步保存并用于后续搜索与阅读。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            GlassTextButton(
              onPressed: _busy ? null : _openBrowser,
              child: AppText(_busy ? '正在打开…' : '打开内置浏览器完成验证 / 登录'),
            ),
            const SizedBox(height: 16),
            const AppText(
              '手动编辑 Cookie',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cookieController,
              enabled: !_busy,
              minLines: 2,
              maxLines: 5,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                hintText: 'key1=value1; key2=value2',
                border: OutlineInputBorder(),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 10),
              AppText(
                _status!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                GlassTextButton(
                  compact: true,
                  onPressed: _busy ? null : _saveManual,
                  child: const AppText('保存手动 Cookie'),
                ),
                GlassTextButton(
                  compact: true,
                  onPressed: _busy ? null : _clearCookies,
                  child: const AppText('清除 Cookie'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
