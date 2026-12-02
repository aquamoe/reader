import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../book_identity.dart';
import '../book_search.dart';
import '../catalog.dart';
import '../publication_catalog.dart';
import '../tag_catalogue.dart';
import 'book_source_http.dart';
import 'book_source_model.dart';
import 'book_source_store.dart';
import 'custom_book_registry.dart';
import 'legado_rule_engine.dart';

class BookSourceTestReport {
  const BookSourceTestReport({
    required this.sourceName,
    required this.keyword,
    required this.searchCount,
    required this.elapsedMs,
    this.firstBookTitle,
    this.firstBookAuthor,
    this.chapterCount = 0,
    this.contentPreview,
    this.error,
    this.needsVerification = false,
    this.failedUrl,
  });

  final String sourceName;
  final String keyword;
  final int searchCount;
  final int elapsedMs;
  final String? firstBookTitle;
  final String? firstBookAuthor;
  final int chapterCount;
  final String? contentPreview;
  final String? error;
  final bool needsVerification;
  final String? failedUrl;

  bool get success => error == null && searchCount > 0;
}

class CustomBookSourceRepository extends NovelRepository
    implements PublicationCatalog, ProgressiveTagCatalogue {
  CustomBookSourceRepository({
    required this.store,
    required this.registry,
    required this.fallback,
    BookSourceHttp? http,
  }) : http = http ?? BookSourceHttp();

  final BookSourceStore store;
  final CustomBookRegistry registry;
  final NovelRepository fallback;
  final BookSourceHttp http;
  final Map<int, Map<String, String>> _bookVars = {};

  Map<String, String> _varsForBook(int bookId) =>
      _bookVars.putIfAbsent(bookId, () => <String, String>{});

  @override
  Future<List<Novel>> list() async {
    await registry.load();
    return registry.allNovels;
  }

  @override
  Future<NovelPage> browse({
    NovelSort sort = NovelSort.lastUpdate,
    int page = 1,
    bool refresh = false,
  }) async {
    await store.load();
    await registry.load();
    for (final source in store.enabledSources) {
      final exploreRule = source.ruleExplore;
      final explorePath = _firstExploreUrl(source.exploreUrl);
      if (!source.isTextSource ||
          exploreRule?.bookList?.trim().isNotEmpty != true ||
          explorePath == null) {
        continue;
      }
      try {
        final resolvedExplore = await LegadoRuleEngine.evalUrlAsync(
          explorePath,
          source: source,
          page: page,
          cookieJar: http.cookieJar,
        );
        if (resolvedExplore.isEmpty) continue;
        final headers = await LegadoRuleEngine.evalHeaderAsync(
          source,
          cookieJar: http.cookieJar,
        );
        final response = await http.request(
          resolvedExplore,
          baseUrl: source.bookSourceUrl,
          sourceHeaders: headers,
          page: page,
          throttleKey: source.bookSourceUrl,
          concurrentRate: source.concurrentRate,
        );
        final ctx = LegadoRuleContext(
          rawBody: response.body,
          baseUrl: response.url,
          source: source,
        );
        final items = await _parseBookList(
          source: source,
          ctx: ctx,
          listRule: exploreRule!.bookList!,
          nameRule: exploreRule.name,
          authorRule: exploreRule.author,
          introRule: exploreRule.intro,
          kindRule: exploreRule.kind,
          lastChapterRule: exploreRule.lastChapter,
          coverRule: exploreRule.coverUrl,
          bookUrlRule: exploreRule.bookUrl,
        );
        if (items.isNotEmpty) {
          return NovelPage(
            items: List.unmodifiable(items),
            page: page,
            totalPages: explorePath.contains('{{page}}') ||
                    explorePath.contains('searchPage')
                ? null
                : page,
          );
        }
      } catch (_) {
        // Fall through to next explore source or local custom registry.
      }
    }
    return NovelPage.fromItems(registry.allNovels, page);
  }

  static String? _firstExploreUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is Map && entry['url'] is String) {
              final url = (entry['url'] as String).trim();
              if (url.isNotEmpty) return url;
            }
          }
        }
      } on FormatException {
        return null;
      }
      return null;
    }
    for (final line in trimmed.split(RegExp(r'[\r\n]+'))) {
      final clean = line.trim();
      if (clean.isEmpty) continue;
      final sep = clean.indexOf('::');
      final url = sep >= 0 ? clean.substring(sep + 2).trim() : clean;
      if (url.isNotEmpty && !url.startsWith('<js>')) {
        return url;
      }
    }
    return null;
  }

  @override
  Future<List<Novel>> search(String query) async {
    final pageResult = await searchPage(query, page: 1);
    return pageResult.items;
  }

  @override
  Future<NovelPage> searchPage(
    String query, {
    int page = 1,
    bool refresh = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      await registry.load();
      return NovelPage.fromItems(registry.allNovels, page);
    }
    await store.load();
    await registry.load();

    final sources = store.enabledSources.where((s) => s.hasSearch).toList();
    if (sources.isEmpty) {
      throw const FormatException('尚未启用自定义书源，请前往「我的 → 书源管理」导入并启用书源');
    }

    final results = <Novel>[];
    final seenIds = <int>{};
    Object? firstError;
    var cursor = 0;

    Future<void> worker() async {
      while (cursor < sources.length) {
        final source = sources[cursor++];
        try {
          final books = await _searchSingleSource(
            source,
            trimmed,
            page: page,
          );
          for (final book in books) {
            if (seenIds.add(book.id)) {
              results.add(book);
            }
          }
        } catch (error) {
          firstError ??= error;
        }
      }
    }

    await Future.wait(
      List.generate(sources.length.clamp(1, 4), (_) => worker()),
    );

    if (results.isEmpty && firstError != null) {
      if (firstError is BookSourceVerificationRequiredException) {
        final v = firstError as BookSourceVerificationRequiredException;
        throw BookSourceVerificationRequiredException(
          url: v.url,
          statusCode: v.statusCode,
          message: '书源触发验证码或安全验证（${v.statusCode}），请前往「我的 → 书源管理」对应书源点击「验证/Cookie」完成人机验证后重试',
        );
      }
      if (firstError is FormatException) throw firstError!;
      throw FormatException('搜索失败：${firstError.toString()}');
    }

    return NovelPage(
      items: List.unmodifiable(results),
      page: page,
      totalPages: results.isEmpty ? page : null,
    );
  }

  @override
  Future<NovelPage> searchFilteredPage(
    String query, {
    BookSearchField field = BookSearchField.all,
    int page = 1,
    bool refresh = false,
  }) async {
    if (field == BookSearchField.all || field == BookSearchField.title) {
      return searchPage(query, page: page, refresh: refresh);
    }
    if (field == BookSearchField.id) {
      await registry.load();
      final trimmed = query.trim();
      final parsedId = int.tryParse(trimmed);
      final matches = parsedId == null
          ? const <Novel>[]
          : <Novel>[?registry.toNovel(parsedId)];
      return NovelPage.fromItems(matches, page);
    }
    final result = await searchPage(query, page: page, refresh: refresh);
    final pattern = BookSearch(query, field: field);
    final filtered = result.items
        .where(
          (book) => pattern.matches(
            title: book.title,
            author: book.author,
            tags: book.genre,
            summary: book.summary,
            id: '${book.id}',
          ),
        )
        .toList();
    return NovelPage(
      items: List.unmodifiable(filtered),
      page: page,
      totalPages: result.totalPages,
      totalItems: filtered.length,
    );
  }

  Future<List<Novel>> _searchSingleSource(
    LegadoBookSource source,
    String query, {
    int page = 1,
  }) async {
    final rawSearchUrl = source.searchUrl?.trim() ?? '';
    final rule = source.ruleSearch;
    if (rawSearchUrl.isEmpty || rule == null || rule.bookList == null) {
      return const [];
    }
    final searchVars = <String, String>{};
    final renderedSearchUrl = await LegadoRuleEngine.evalUrlAsync(
      rawSearchUrl,
      source: source,
      key: query,
      page: page,
      vars: searchVars,
      cookieJar: http.cookieJar,
    );
    if (renderedSearchUrl.isEmpty) {
      return const [];
    }
    final headers = await LegadoRuleEngine.evalHeaderAsync(
      source,
      cookieJar: http.cookieJar,
    );
    final response = await http.request(
      renderedSearchUrl,
      baseUrl: source.bookSourceUrl,
      sourceHeaders: headers,
      key: query,
      page: page,
      throttleKey: source.bookSourceUrl,
      concurrentRate: source.concurrentRate,
    );
    var ctx = LegadoRuleContext(
      rawBody: response.body,
      baseUrl: response.url,
      vars: searchVars,
      source: source,
    );
    if (rule.init != null && rule.init!.trim().isNotEmpty) {
      final scoped = await LegadoRuleEngine.selectElementsAsync(
        ctx,
        rule.init,
        source: source,
        cookieJar: http.cookieJar,
      );
      if (scoped.isNotEmpty) ctx = scoped.first;
    }
    return _parseBookList(
      source: source,
      ctx: ctx,
      listRule: rule.bookList!,
      nameRule: rule.name,
      authorRule: rule.author,
      introRule: rule.intro,
      kindRule: rule.kind,
      lastChapterRule: rule.lastChapter,
      coverRule: rule.coverUrl,
      bookUrlRule: rule.bookUrl,
    );
  }

  Future<List<Novel>> _parseBookList({
    required LegadoBookSource source,
    required LegadoRuleContext ctx,
    required String listRule,
    String? nameRule,
    String? authorRule,
    String? introRule,
    String? kindRule,
    String? lastChapterRule,
    String? coverRule,
    String? bookUrlRule,
  }) async {
    final elements = await LegadoRuleEngine.selectElementsAsync(
      ctx,
      listRule,
      source: source,
      cookieJar: http.cookieJar,
    );
    final novels = <Novel>[];
    final seenUrls = <String>{};

    for (final itemCtx in elements) {
      final name = await LegadoRuleEngine.selectStringAsync(
        itemCtx,
        nameRule,
        source: source,
        cookieJar: http.cookieJar,
      );
      if (name.isEmpty) continue;
      var bookUrl = '';
      if (bookUrlRule != null && bookUrlRule.trim().isNotEmpty) {
        final renderedRule = await LegadoRuleEngine.evalUrlAsync(
          bookUrlRule,
          source: source,
          vars: itemCtx.vars,
          cookieJar: http.cookieJar,
          itemCtx: itemCtx,
        );
        if (renderedRule == bookUrlRule.trim() ||
            LegadoRuleEngine.containsJs(bookUrlRule)) {
          bookUrl = await LegadoRuleEngine.selectStringAsync(
            itemCtx,
            bookUrlRule,
            isUrl: true,
            source: source,
            cookieJar: http.cookieJar,
          );
        } else {
          bookUrl = BookSourceHttp.resolveUrl(itemCtx.baseUrl, renderedRule);
        }
      }
      if (bookUrl.isEmpty) {
        bookUrl = ctx.baseUrl;
      }
      if (!seenUrls.add(bookUrl)) continue;

      final author = await LegadoRuleEngine.selectStringAsync(
        itemCtx,
        authorRule,
        source: source,
        cookieJar: http.cookieJar,
      );
      final intro = await LegadoRuleEngine.selectStringAsync(
        itemCtx,
        introRule,
        source: source,
        cookieJar: http.cookieJar,
      );
      final kind = await LegadoRuleEngine.selectStringAsync(
        itemCtx,
        kindRule,
        source: source,
        cookieJar: http.cookieJar,
      );
      final lastChapter = await LegadoRuleEngine.selectStringAsync(
        itemCtx,
        lastChapterRule,
        source: source,
        cookieJar: http.cookieJar,
      );
      final coverUrl = await LegadoRuleEngine.selectStringAsync(
        itemCtx,
        coverRule,
        isUrl: true,
        source: source,
        cookieJar: http.cookieJar,
      );

      final novel = await registry.registerOrUpdate(
        sourceUrl: source.bookSourceUrl,
        sourceName: source.bookSourceName,
        bookUrl: bookUrl,
        title: name,
        author: author,
        genre: _cleanKind(kind),
        summary: intro,
        coverUrl: coverUrl,
        lastUpdate: lastChapter,
      );
      if (itemCtx.vars.isNotEmpty) {
        _varsForBook(novel.id).addAll(itemCtx.vars);
      }
      novels.add(novel);
    }
    return novels;
  }

  static String _cleanKind(String raw) => raw
      .split(RegExp(r'[\r\n]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join(' · ');

  @override
  Future<Novel?> find(int id) async {
    if (isCustomSourceBook(id)) {
      await registry.load();
      return registry.toNovel(id);
    }
    return fallback.find(id);
  }

  @override
  Future<Novel> detail(Novel novel) async {
    if (!isCustomSourceBook(novel.id)) {
      return fallback.detail(novel);
    }
    await store.load();
    await registry.load();
    final record = registry.byId(novel.id);
    if (record == null) {
      throw const FormatException('找不到该书源书籍记录，请重新搜索');
    }
    final source = store.byUrl(record.sourceUrl);
    if (source == null || source.ruleBookInfo == null) {
      return record.toNovel();
    }
    final infoRule = source.ruleBookInfo!;
    final hasAnyRule = [
      infoRule.name,
      infoRule.author,
      infoRule.intro,
      infoRule.kind,
      infoRule.coverUrl,
      infoRule.tocUrl,
      infoRule.lastChapter,
    ].any((r) => r != null && r.trim().isNotEmpty);
    if (!hasAnyRule) {
      return record.toNovel();
    }

    final headers = await LegadoRuleEngine.evalHeaderAsync(
      source,
      cookieJar: http.cookieJar,
    );
    final response = await http.request(
      record.bookUrl,
      baseUrl: source.bookSourceUrl,
      sourceHeaders: headers,
      throttleKey: source.bookSourceUrl,
      concurrentRate: source.concurrentRate,
    );
    final bookInfoMap = <String, Object?>{
      'name': record.title,
      'author': record.author,
      'bookUrl': record.bookUrl,
      'tocUrl': record.tocUrl ?? '',
      'origin': record.sourceUrl,
    };
    var ctx = LegadoRuleContext(
      rawBody: response.body,
      baseUrl: response.url,
      vars: _varsForBook(novel.id),
      source: source,
      bookInfo: bookInfoMap,
    );
    if (infoRule.init != null && infoRule.init!.trim().isNotEmpty) {
      final scoped = await LegadoRuleEngine.selectElementsAsync(
        ctx,
        infoRule.init,
        source: source,
        cookieJar: http.cookieJar,
      );
      if (scoped.isNotEmpty) ctx = scoped.first;
    }

    final name = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.name,
      source: source,
      cookieJar: http.cookieJar,
    );
    final author = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.author,
      source: source,
      cookieJar: http.cookieJar,
    );
    final intro = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.intro,
      source: source,
      cookieJar: http.cookieJar,
    );
    final kind = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.kind,
      source: source,
      cookieJar: http.cookieJar,
    );
    final lastChapter = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.lastChapter,
      source: source,
      cookieJar: http.cookieJar,
    );
    final coverUrl = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.coverUrl,
      isUrl: true,
      source: source,
      cookieJar: http.cookieJar,
    );
    final tocUrl = await LegadoRuleEngine.selectStringAsync(
      ctx,
      infoRule.tocUrl,
      isUrl: true,
      source: source,
      cookieJar: http.cookieJar,
    );

    return registry.registerOrUpdate(
      sourceUrl: source.bookSourceUrl,
      sourceName: source.bookSourceName,
      bookUrl: record.bookUrl,
      title: name.isEmpty ? record.title : name,
      author: author,
      genre: _cleanKind(kind),
      summary: intro,
      coverUrl: coverUrl,
      tocUrl: tocUrl.isEmpty ? record.tocUrl : tocUrl,
      lastUpdate: lastChapter,
      isComplete: kind.contains('完结') || kind.contains('完本'),
    );
  }

  @override
  Future<List<NovelChapter>> chapters(int id) async {
    if (!isCustomSourceBook(id)) {
      return fallback.chapters(id);
    }
    await store.load();
    await registry.load();
    final record = registry.byId(id);
    if (record == null) {
      throw const FormatException('找不到该书源书籍记录，请重新搜索');
    }
    final source = store.byUrl(record.sourceUrl);
    final tocRule = source?.ruleToc;
    if (source == null ||
        tocRule == null ||
        tocRule.chapterList?.trim().isNotEmpty != true) {
      throw const FormatException('书源缺少目录规则（ruleToc.chapterList）');
    }

    final startUrl = record.tocUrl?.isNotEmpty == true
        ? record.tocUrl!
        : record.bookUrl;
    final items = <({String title, String url, bool isVolume})>[];
    final visitedPages = <String>{};
    String? nextUrl = startUrl;
    var pageCount = 0;
    final headers = await LegadoRuleEngine.evalHeaderAsync(
      source,
      cookieJar: http.cookieJar,
    );
    final bookVars = _varsForBook(id);
    final bookInfoMap = <String, Object?>{
      'name': record.title,
      'author': record.author,
      'bookUrl': record.bookUrl,
      'tocUrl': startUrl,
      'origin': record.sourceUrl,
    };

    while (nextUrl != null &&
        nextUrl.isNotEmpty &&
        pageCount < 30 &&
        visitedPages.add(nextUrl)) {
      pageCount++;
      final response = await http.request(
        nextUrl,
        baseUrl: source.bookSourceUrl,
        sourceHeaders: headers,
        throttleKey: source.bookSourceUrl,
        concurrentRate: source.concurrentRate,
      );
      var pageBody = response.body;
      if (tocRule.preUpdateJs != null &&
          tocRule.preUpdateJs!.trim().isNotEmpty) {
        final preCtx = LegadoRuleContext(
          rawBody: pageBody,
          baseUrl: response.url,
          vars: bookVars,
          source: source,
          bookInfo: bookInfoMap,
        );
        final preOut = await LegadoRuleEngine.selectStringAsync(
          preCtx,
          tocRule.preUpdateJs,
          source: source,
          cookieJar: http.cookieJar,
        );
        if (preOut.isNotEmpty) pageBody = preOut;
      }
      final ctx = LegadoRuleContext(
        rawBody: pageBody,
        baseUrl: response.url,
        vars: bookVars,
        source: source,
        bookInfo: bookInfoMap,
      );
      final chapterContexts = await LegadoRuleEngine.selectElementsAsync(
        ctx,
        tocRule.chapterList,
        source: source,
        cookieJar: http.cookieJar,
      );
      for (final chCtx in chapterContexts) {
        final title = await LegadoRuleEngine.selectStringAsync(
          chCtx,
          tocRule.chapterName,
          source: source,
          cookieJar: http.cookieJar,
        );
        final url = await LegadoRuleEngine.selectStringAsync(
          chCtx,
          tocRule.chapterUrl,
          isUrl: true,
          source: source,
          cookieJar: http.cookieJar,
        );
        final isVolumeFlag = tocRule.isVolume != null &&
                tocRule.isVolume!.trim().isNotEmpty
            ? _isTruthy(
                await LegadoRuleEngine.selectStringAsync(
                  chCtx,
                  tocRule.isVolume,
                  source: source,
                  cookieJar: http.cookieJar,
                ),
              )
            : false;
        if (title.isEmpty && url.isEmpty) continue;
        final treatAsVolume = isVolumeFlag || url.isEmpty;
        items.add((
          title: title,
          url: treatAsVolume && url.isEmpty
              ? ''
              : (url.isEmpty ? response.url : url),
          isVolume: treatAsVolume,
        ));
      }

      if (tocRule.nextTocUrl == null || tocRule.nextTocUrl!.trim().isEmpty) {
        nextUrl = null;
      } else {
        final candidate = await LegadoRuleEngine.selectStringAsync(
          ctx,
          tocRule.nextTocUrl,
          isUrl: true,
          source: source,
          cookieJar: http.cookieJar,
        );
        nextUrl = candidate.isEmpty || visitedPages.contains(candidate)
            ? null
            : candidate;
      }
    }

    final parsedChapters = await registry.updateChapters(id, items);
    if (parsedChapters.isEmpty) {
      throw const FormatException('未能解析到章节目录，请检查书源目录规则');
    }
    return parsedChapters;
  }

  static bool _isTruthy(String value) {
    final lower = value.trim().toLowerCase();
    return lower == 'true' || lower == '1' || lower == 'yes';
  }

  @override
  Future<String> chapterContent(int novelId, NovelChapter chapter) async {
    if (!isCustomSourceBook(novelId)) {
      return fallback.chapterContent(novelId, chapter);
    }
    await store.load();
    await registry.load();
    final record = registry.byId(novelId);
    if (record == null) {
      throw const FormatException('找不到该书源书籍记录');
    }
    final source = store.byUrl(record.sourceUrl);
    final contentRule = source?.ruleContent;
    if (source == null ||
        contentRule == null ||
        contentRule.content?.trim().isNotEmpty != true) {
      throw const FormatException('书源缺少正文规则（ruleContent.content）');
    }
    final chapterUrl = registry.chapterUrlOf(novelId, chapter.id);
    if (chapterUrl == null || chapterUrl.isEmpty) {
      throw const FormatException('章节地址缺失，请刷新目录后重试');
    }

    final parts = <String>[];
    final visitedPages = <String>{};
    String? nextUrl = chapterUrl;
    var pageCount = 0;
    final headers = await LegadoRuleEngine.evalHeaderAsync(
      source,
      cookieJar: http.cookieJar,
    );
    final bookVars = _varsForBook(novelId);
    final bookInfoMap = <String, Object?>{
      'name': record.title,
      'author': record.author,
      'bookUrl': record.bookUrl,
      'tocUrl': record.tocUrl ?? '',
      'origin': record.sourceUrl,
    };
    final chapterInfoMap = <String, Object?>{
      'title': chapter.title,
      'url': chapterUrl,
      'index': chapter.id,
    };

    while (nextUrl != null &&
        nextUrl.isNotEmpty &&
        pageCount < 20 &&
        visitedPages.add(nextUrl)) {
      pageCount++;
      final response = await http.request(
        nextUrl,
        baseUrl: source.bookSourceUrl,
        sourceHeaders: {
          ...headers,
          'Referer': record.bookUrl,
        },
        throttleKey: source.bookSourceUrl,
        concurrentRate: source.concurrentRate,
      );
      final ctx = LegadoRuleContext(
        rawBody: response.body,
        baseUrl: response.url,
        vars: bookVars,
        source: source,
        bookInfo: bookInfoMap,
        chapterInfo: chapterInfoMap,
      );
      final rawHtml = await LegadoRuleEngine.selectStringAsync(
        ctx,
        contentRule.content,
        source: source,
        cookieJar: http.cookieJar,
        title: chapter.title,
      );
      final formatted = LegadoRuleEngine.formatChapterContent(
        rawHtml,
        baseUrl: response.url,
        replaceRegex: contentRule.replaceRegex,
      );
      if (formatted.isNotEmpty) {
        parts.add(formatted);
      }

      if (contentRule.nextContentUrl == null ||
          contentRule.nextContentUrl!.trim().isEmpty) {
        nextUrl = null;
      } else {
        final candidate = await LegadoRuleEngine.selectStringAsync(
          ctx,
          contentRule.nextContentUrl,
          isUrl: true,
          source: source,
          cookieJar: http.cookieJar,
          title: chapter.title,
        );
        nextUrl = candidate.isEmpty || visitedPages.contains(candidate)
            ? null
            : candidate;
      }
    }

    final fullText = parts.join('\n\n').trim();
    if (fullText.isEmpty) {
      throw const FormatException('章节正文解析为空，请检查书源正文规则');
    }
    return fullText;
  }

  Future<Uint8List?> fetchCoverBytes(int aid, String url) async {
    await store.load();
    await registry.load();
    final headers = <String, String>{};
    if (isCustomSourceBook(aid)) {
      final record = registry.byId(aid);
      if (record != null) {
        final source = store.byUrl(record.sourceUrl);
        if (source != null) {
          headers.addAll(source.parsedHeaders);
        }
        headers.putIfAbsent('Referer', () => record.bookUrl);
      }
    }
    return http.fetchBytes(url, headers: headers);
  }

  Future<Uint8List> fetchIllustrationBytes(String url) async {
    await store.load();
    final headers = <String, String>{};
    final uri = Uri.tryParse(url);
    if (uri != null && uri.host.isNotEmpty) {
      for (final source in store.sources) {
        final sourceUri = Uri.tryParse(source.bookSourceUrl);
        if (sourceUri != null && sourceUri.host == uri.host) {
          headers.addAll(source.parsedHeaders);
          headers.putIfAbsent('Referer', () => source.bookSourceUrl);
          break;
        }
      }
    }
    return http.fetchBytes(url, headers: headers);
  }

  Future<BookSourceTestReport> testSource(
    LegadoBookSource source,
    String keyword,
  ) async {
    final watch = Stopwatch()..start();
    final query = keyword.trim().isEmpty ? '我的' : keyword.trim();
    var stage = '搜索阶段';
    try {
      if (!source.hasSearch) {
        throw const FormatException('该书源未配置有效的 searchUrl 或 ruleSearch.bookList');
      }
      final books = await _searchSingleSource(source, query, page: 1);
      if (books.isEmpty) {
        watch.stop();
        return BookSourceTestReport(
          sourceName: source.bookSourceName,
          keyword: query,
          searchCount: 0,
          elapsedMs: watch.elapsedMilliseconds,
          error: '搜索阶段：返回 0 条结果',
        );
      }
      stage = '详情阶段';
      final first = books.first;
      final detailed = await detail(first);
      stage = '目录阶段';
      final toc = await chapters(detailed.id);
      stage = '正文阶段';
      String? preview;
      if (toc.isNotEmpty) {
        final body = await chapterContent(detailed.id, toc.first);
        preview = body.length > 160 ? '${body.substring(0, 160)}…' : body;
      }
      watch.stop();
      return BookSourceTestReport(
        sourceName: source.bookSourceName,
        keyword: query,
        searchCount: books.length,
        elapsedMs: watch.elapsedMilliseconds,
        firstBookTitle: detailed.title,
        firstBookAuthor: detailed.author,
        chapterCount: toc.length,
        contentPreview: preview,
      );
    } on BookSourceVerificationRequiredException catch (error) {
      watch.stop();
      return BookSourceTestReport(
        sourceName: source.bookSourceName,
        keyword: query,
        searchCount: 0,
        elapsedMs: watch.elapsedMilliseconds,
        error: '$stage：${error.message}',
        needsVerification: true,
        failedUrl: error.url,
      );
    } catch (error) {
      watch.stop();
      final msg = error is FormatException ? error.message : error.toString();
      return BookSourceTestReport(
        sourceName: source.bookSourceName,
        keyword: query,
        searchCount: 0,
        elapsedMs: watch.elapsedMilliseconds,
        error: '$stage：$msg',
      );
    }
  }

  @override
  Future<List<PublicationLibrary>> publicationLibraries({
    bool refresh = false,
  }) => fallback is PublicationCatalog
      ? (fallback as PublicationCatalog).publicationLibraries(refresh: refresh)
      : Future.value(const []);

  @override
  Future<NovelPage> browsePublication(
    int libraryId, {
    int page = 1,
    bool refresh = false,
  }) => fallback is PublicationCatalog
      ? (fallback as PublicationCatalog).browsePublication(
          libraryId,
          page: page,
          refresh: refresh,
        )
      : Future.value(NovelPage(items: const [], page: page, totalPages: page));

  @override
  Future<NovelPage> tagPage(
    String tag, {
    int page = 1,
    bool refresh = false,
    bool Function()? current,
    TagProgressCallback? onProgress,
  }) => searchFilteredPage(
    tag,
    field: BookSearchField.tags,
    page: page,
    refresh: refresh,
  );
}
