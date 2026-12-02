import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import 'book_source_http.dart';
import 'legado_rule_engine.dart';
import 'rss_source_model.dart';

class RssFeedPageResult {
  const RssFeedPageResult({
    required this.articles,
    this.nextPageUrl,
    required this.currentUrl,
  });

  final List<RssArticle> articles;
  final String? nextPageUrl;
  final String currentUrl;
}

class RssSourceService {
  RssSourceService(this.http);

  final BookSourceHttp http;

  Future<RssFeedPageResult> fetchArticles(
    LegadoRssSource source, {
    String? url,
  }) async {
    final target = (url != null && url.trim().isNotEmpty)
        ? url.trim()
        : source.sourceUrl;
    final response = await http.request(
      target,
      baseUrl: source.sourceUrl,
      sourceHeaders: source.parsedHeaders,
    );

    if (source.ruleArticles != null &&
        source.ruleArticles!.trim().isNotEmpty) {
      final ctx = LegadoRuleContext(
        rawBody: response.body,
        baseUrl: response.url,
      );
      final elements = await LegadoRuleEngine.selectElementsAsync(
        ctx,
        source.ruleArticles,
      );
      final articles = <RssArticle>[];
      final seen = <String>{};
      for (final itemCtx in elements) {
        final title = await LegadoRuleEngine.selectStringAsync(
          itemCtx,
          source.ruleTitle,
        );
        final link = await LegadoRuleEngine.selectStringAsync(
          itemCtx,
          source.ruleLink,
          isUrl: true,
        );
        if (title.isEmpty && link.isEmpty) continue;
        final resolvedLink = link.isEmpty ? response.url : link;
        if (!seen.add('$title::$resolvedLink')) continue;
        final pubDate = await LegadoRuleEngine.selectStringAsync(
          itemCtx,
          source.rulePubDate,
        );
        final desc = await LegadoRuleEngine.selectStringAsync(
          itemCtx,
          source.ruleDescription,
        );
        final image = await LegadoRuleEngine.selectStringAsync(
          itemCtx,
          source.ruleImage,
          isUrl: true,
        );
        articles.add(
          RssArticle(
            title: title.isEmpty ? resolvedLink : title,
            link: resolvedLink,
            pubDate: pubDate.isEmpty ? null : pubDate,
            description: desc.isEmpty ? null : desc,
            image: image.isEmpty ? null : image,
          ),
        );
      }
      final nextUrl = source.ruleNextPage != null &&
              source.ruleNextPage!.trim().isNotEmpty
          ? await LegadoRuleEngine.selectStringAsync(
              ctx,
              source.ruleNextPage,
              isUrl: true,
            )
          : '';
      return RssFeedPageResult(
        articles: articles,
        nextPageUrl: nextUrl.isEmpty || nextUrl == response.url ? null : nextUrl,
        currentUrl: response.url,
      );
    }

    final xmlArticles = _parseXmlFeed(response.body, response.url);
    if (xmlArticles.isNotEmpty) {
      return RssFeedPageResult(
        articles: xmlArticles,
        currentUrl: response.url,
      );
    }

    final htmlArticles = _parseHtmlLinksFallback(response.body, response.url);
    return RssFeedPageResult(
      articles: htmlArticles,
      currentUrl: response.url,
    );
  }

  Future<String> fetchArticleContent(
    LegadoRssSource source,
    RssArticle article,
  ) async {
    if (source.ruleContent != null && source.ruleContent!.trim().isNotEmpty) {
      final response = await http.request(
        article.link,
        baseUrl: source.sourceUrl,
        sourceHeaders: {
          ...source.parsedHeaders,
          'Referer': source.sourceUrl,
        },
      );
      final ctx = LegadoRuleContext(
        rawBody: response.body,
        baseUrl: response.url,
      );
      final rawHtml = await LegadoRuleEngine.selectStringAsync(
        ctx,
        source.ruleContent,
      );
      final formatted = LegadoRuleEngine.formatChapterContent(
        rawHtml,
        baseUrl: response.url,
      );
      if (formatted.isNotEmpty) return formatted;
    }

    final fallbackRaw = (article.content?.isNotEmpty == true
            ? article.content
            : article.description) ??
        '';
    if (fallbackRaw.trim().isNotEmpty) {
      final formatted = LegadoRuleEngine.formatChapterContent(
        fallbackRaw,
        baseUrl: article.link,
      );
      return formatted.isNotEmpty ? formatted : fallbackRaw.trim();
    }
    return '';
  }

  static List<RssArticle> _parseXmlFeed(String raw, String baseUrl) {
    final trimmed = raw.trimLeft();
    if (!trimmed.startsWith('<')) return const [];
    try {
      final doc = XmlDocument.parse(raw);
      final articles = <RssArticle>[];

      // RSS 2.0 / 1.0 <item>
      for (final item in doc.findAllElements('item')) {
        final title = _xmlChildText(item, 'title');
        final rawLink = _xmlChildText(item, 'link');
        final link = rawLink.isNotEmpty
            ? BookSourceHttp.resolveUrl(baseUrl, rawLink)
            : baseUrl;
        final pubDate = _xmlFirstNonEmpty(item, const [
          'pubDate',
          'dc:date',
          'published',
          'updated',
        ]);
        final desc = _xmlChildText(item, 'description');
        final encoded = _xmlChildText(item, 'content:encoded');
        final image = _extractFirstImageUrl(
          encoded.isNotEmpty ? encoded : desc,
          item,
          baseUrl,
        );
        if (title.isEmpty && link.isEmpty) continue;
        articles.add(
          RssArticle(
            title: title.isEmpty ? link : title,
            link: link,
            pubDate: pubDate.isEmpty ? null : pubDate,
            description: desc.isEmpty ? null : _stripHtmlSummary(desc),
            image: image,
            content: encoded.isNotEmpty ? encoded : desc,
          ),
        );
      }

      if (articles.isNotEmpty) return articles;

      // Atom <entry>
      for (final entry in doc.findAllElements('entry')) {
        final title = _xmlChildText(entry, 'title');
        var rawLink = '';
        for (final linkEl in entry.findElements('link')) {
          final rel = linkEl.getAttribute('rel') ?? 'alternate';
          final href = linkEl.getAttribute('href')?.trim() ?? '';
          if (href.isNotEmpty && (rel == 'alternate' || rawLink.isEmpty)) {
            rawLink = href;
          }
        }
        final link = rawLink.isNotEmpty
            ? BookSourceHttp.resolveUrl(baseUrl, rawLink)
            : baseUrl;
        final pubDate = _xmlFirstNonEmpty(entry, const ['updated', 'published']);
        final summary = _xmlChildText(entry, 'summary');
        final content = _xmlChildText(entry, 'content');
        final image = _extractFirstImageUrl(
          content.isNotEmpty ? content : summary,
          entry,
          baseUrl,
        );
        if (title.isEmpty && link.isEmpty) continue;
        articles.add(
          RssArticle(
            title: title.isEmpty ? link : title,
            link: link,
            pubDate: pubDate.isEmpty ? null : pubDate,
            description: summary.isEmpty ? null : _stripHtmlSummary(summary),
            image: image,
            content: content.isNotEmpty ? content : summary,
          ),
        );
      }
      return articles;
    } on XmlException {
      return const [];
    }
  }

  static List<RssArticle> _parseHtmlLinksFallback(String raw, String baseUrl) {
    final doc = html_parser.parse(raw);
    final result = <RssArticle>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('a[href]')) {
      final href = anchor.attributes['href']?.trim() ?? '';
      if (href.isEmpty ||
          href.startsWith('#') ||
          href.startsWith('javascript:')) {
        continue;
      }
      final title = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.length < 2) continue;
      final resolved = BookSourceHttp.resolveUrl(baseUrl, href);
      if (resolved.isEmpty || !seen.add('$title::$resolved')) continue;
      result.add(RssArticle(title: title, link: resolved));
      if (result.length >= 60) break;
    }
    return result;
  }

  static String _xmlChildText(XmlElement parent, String name) {
    for (final child in parent.childElements) {
      if (child.name.qualified == name || child.name.local == name) {
        return child.innerText.trim();
      }
    }
    return '';
  }

  static String _xmlFirstNonEmpty(XmlElement parent, List<String> names) {
    for (final name in names) {
      final text = _xmlChildText(parent, name);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  static String? _extractFirstImageUrl(
    String htmlText,
    XmlElement parent,
    String baseUrl,
  ) {
    for (final child in parent.childElements) {
      if (child.name.local == 'enclosure') {
        final type = child.getAttribute('type') ?? '';
        final url = child.getAttribute('url')?.trim() ?? '';
        if (type.startsWith('image/') && url.isNotEmpty) {
          return BookSourceHttp.resolveUrl(baseUrl, url);
        }
      }
    }
    if (htmlText.isEmpty) return null;
    final match = RegExp(
      r'''<img[^>]+src\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(htmlText);
    final rawSrc = match?.group(1)?.trim() ?? '';
    if (rawSrc.isEmpty) return null;
    final resolved = BookSourceHttp.resolveUrl(baseUrl, rawSrc);
    return resolved.isEmpty ? null : resolved;
  }

  static String _stripHtmlSummary(String htmlText) {
    final doc = html_parser.parseFragment(htmlText);
    return doc.text?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  }
}
