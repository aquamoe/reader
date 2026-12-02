import 'dart:convert';

String? _asNullableString(Object? value) {
  if (value == null) return null;
  if (value is String) return value;
  return value.toString();
}

int _asInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

bool _asBool(Object? value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final lower = value.trim().toLowerCase();
    if (lower == 'true' || lower == '1' || lower == 'yes') return true;
    if (lower == 'false' || lower == '0' || lower == 'no') return false;
  }
  return fallback;
}

Map<String, dynamic>? _asRuleMap(Object? value) {
  if (value == null) return null;
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return {
      for (final entry in value.entries) entry.key.toString(): entry.value,
    };
  }
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries) entry.key.toString(): entry.value,
        };
      }
    } on FormatException {
      return null;
    }
  }
  return null;
}

void _putIfNonNull(Map<String, Object?> map, String key, String? value) {
  if (value != null && value.isNotEmpty) {
    map[key] = value;
  }
}

class LegadoSearchRule {
  const LegadoSearchRule({
    this.init,
    this.bookList,
    this.name,
    this.author,
    this.intro,
    this.kind,
    this.lastChapter,
    this.coverUrl,
    this.bookUrl,
    this.wordCount,
    this.checkKeyWord,
  });

  final String? init;
  final String? bookList;
  final String? name;
  final String? author;
  final String? intro;
  final String? kind;
  final String? lastChapter;
  final String? coverUrl;
  final String? bookUrl;
  final String? wordCount;
  final String? checkKeyWord;

  factory LegadoSearchRule.fromJson(Map<String, dynamic> json) =>
      LegadoSearchRule(
        init: _asNullableString(json['init']),
        bookList: _asNullableString(json['bookList']),
        name: _asNullableString(json['name']),
        author: _asNullableString(json['author']),
        intro: _asNullableString(json['intro']),
        kind: _asNullableString(json['kind']),
        lastChapter: _asNullableString(json['lastChapter']),
        coverUrl: _asNullableString(json['coverUrl']),
        bookUrl: _asNullableString(json['bookUrl']),
        wordCount: _asNullableString(json['wordCount']),
        checkKeyWord: _asNullableString(json['checkKeyWord']),
      );

  Map<String, Object?> toJson() {
    final map = <String, Object?>{};
    _putIfNonNull(map, 'init', init);
    _putIfNonNull(map, 'bookList', bookList);
    _putIfNonNull(map, 'name', name);
    _putIfNonNull(map, 'author', author);
    _putIfNonNull(map, 'intro', intro);
    _putIfNonNull(map, 'kind', kind);
    _putIfNonNull(map, 'lastChapter', lastChapter);
    _putIfNonNull(map, 'coverUrl', coverUrl);
    _putIfNonNull(map, 'bookUrl', bookUrl);
    _putIfNonNull(map, 'wordCount', wordCount);
    _putIfNonNull(map, 'checkKeyWord', checkKeyWord);
    return map;
  }
}

class LegadoBookInfoRule {
  const LegadoBookInfoRule({
    this.init,
    this.name,
    this.author,
    this.intro,
    this.kind,
    this.lastChapter,
    this.coverUrl,
    this.tocUrl,
    this.wordCount,
  });

  final String? init;
  final String? name;
  final String? author;
  final String? intro;
  final String? kind;
  final String? lastChapter;
  final String? coverUrl;
  final String? tocUrl;
  final String? wordCount;

  factory LegadoBookInfoRule.fromJson(Map<String, dynamic> json) =>
      LegadoBookInfoRule(
        init: _asNullableString(json['init']),
        name: _asNullableString(json['name']),
        author: _asNullableString(json['author']),
        intro: _asNullableString(json['intro']),
        kind: _asNullableString(json['kind']),
        lastChapter: _asNullableString(json['lastChapter']),
        coverUrl: _asNullableString(json['coverUrl']),
        tocUrl: _asNullableString(json['tocUrl']),
        wordCount: _asNullableString(json['wordCount']),
      );

  Map<String, Object?> toJson() {
    final map = <String, Object?>{};
    _putIfNonNull(map, 'init', init);
    _putIfNonNull(map, 'name', name);
    _putIfNonNull(map, 'author', author);
    _putIfNonNull(map, 'intro', intro);
    _putIfNonNull(map, 'kind', kind);
    _putIfNonNull(map, 'lastChapter', lastChapter);
    _putIfNonNull(map, 'coverUrl', coverUrl);
    _putIfNonNull(map, 'tocUrl', tocUrl);
    _putIfNonNull(map, 'wordCount', wordCount);
    return map;
  }
}

class LegadoTocRule {
  const LegadoTocRule({
    this.preUpdateJs,
    this.chapterList,
    this.chapterName,
    this.chapterUrl,
    this.nextTocUrl,
    this.isVolume,
    this.updateTime,
  });

  final String? preUpdateJs;
  final String? chapterList;
  final String? chapterName;
  final String? chapterUrl;
  final String? nextTocUrl;
  final String? isVolume;
  final String? updateTime;

  factory LegadoTocRule.fromJson(Map<String, dynamic> json) => LegadoTocRule(
    preUpdateJs: _asNullableString(json['preUpdateJs']),
    chapterList: _asNullableString(json['chapterList']),
    chapterName: _asNullableString(json['chapterName']),
    chapterUrl: _asNullableString(json['chapterUrl']),
    nextTocUrl: _asNullableString(json['nextTocUrl']),
    isVolume: _asNullableString(json['isVolume']),
    updateTime: _asNullableString(json['updateTime']),
  );

  Map<String, Object?> toJson() {
    final map = <String, Object?>{};
    _putIfNonNull(map, 'preUpdateJs', preUpdateJs);
    _putIfNonNull(map, 'chapterList', chapterList);
    _putIfNonNull(map, 'chapterName', chapterName);
    _putIfNonNull(map, 'chapterUrl', chapterUrl);
    _putIfNonNull(map, 'nextTocUrl', nextTocUrl);
    _putIfNonNull(map, 'isVolume', isVolume);
    _putIfNonNull(map, 'updateTime', updateTime);
    return map;
  }
}

class LegadoContentRule {
  const LegadoContentRule({
    this.content,
    this.nextContentUrl,
    this.replaceRegex,
    this.title,
  });

  final String? content;
  final String? nextContentUrl;
  final String? replaceRegex;
  final String? title;

  factory LegadoContentRule.fromJson(Map<String, dynamic> json) =>
      LegadoContentRule(
        content: _asNullableString(json['content']),
        nextContentUrl: _asNullableString(json['nextContentUrl']),
        replaceRegex: _asNullableString(json['replaceRegex']),
        title: _asNullableString(json['title']),
      );

  Map<String, Object?> toJson() {
    final map = <String, Object?>{};
    _putIfNonNull(map, 'content', content);
    _putIfNonNull(map, 'nextContentUrl', nextContentUrl);
    _putIfNonNull(map, 'replaceRegex', replaceRegex);
    _putIfNonNull(map, 'title', title);
    return map;
  }
}

class LegadoExploreRule {
  const LegadoExploreRule({
    this.bookList,
    this.name,
    this.author,
    this.intro,
    this.kind,
    this.lastChapter,
    this.coverUrl,
    this.bookUrl,
  });

  final String? bookList;
  final String? name;
  final String? author;
  final String? intro;
  final String? kind;
  final String? lastChapter;
  final String? coverUrl;
  final String? bookUrl;

  factory LegadoExploreRule.fromJson(Map<String, dynamic> json) =>
      LegadoExploreRule(
        bookList: _asNullableString(json['bookList']),
        name: _asNullableString(json['name']),
        author: _asNullableString(json['author']),
        intro: _asNullableString(json['intro']),
        kind: _asNullableString(json['kind']),
        lastChapter: _asNullableString(json['lastChapter']),
        coverUrl: _asNullableString(json['coverUrl']),
        bookUrl: _asNullableString(json['bookUrl']),
      );

  Map<String, Object?> toJson() {
    final map = <String, Object?>{};
    _putIfNonNull(map, 'bookList', bookList);
    _putIfNonNull(map, 'name', name);
    _putIfNonNull(map, 'author', author);
    _putIfNonNull(map, 'intro', intro);
    _putIfNonNull(map, 'kind', kind);
    _putIfNonNull(map, 'lastChapter', lastChapter);
    _putIfNonNull(map, 'coverUrl', coverUrl);
    _putIfNonNull(map, 'bookUrl', bookUrl);
    return map;
  }
}

class LegadoBookSource {
  const LegadoBookSource({
    required this.bookSourceUrl,
    required this.bookSourceName,
    this.bookSourceGroup,
    this.bookSourceType = 0,
    this.bookSourceComment,
    this.enabled = true,
    this.enabledCookieJar = true,
    this.customOrder = 0,
    this.header,
    this.loginUrl,
    this.jsLib,
    this.concurrentRate,
    this.searchUrl,
    this.exploreUrl,
    this.bookUrlPattern,
    this.lastUpdateTime = 0,
    this.ruleSearch,
    this.ruleBookInfo,
    this.ruleToc,
    this.ruleContent,
    this.ruleExplore,
  });

  final String bookSourceUrl;
  final String bookSourceName;
  final String? bookSourceGroup;
  final int bookSourceType;
  final String? bookSourceComment;
  final bool enabled;
  final bool enabledCookieJar;
  final int customOrder;
  final String? header;
  final String? loginUrl;
  final String? jsLib;
  final String? concurrentRate;
  final String? searchUrl;
  final String? exploreUrl;
  final String? bookUrlPattern;
  final int lastUpdateTime;
  final LegadoSearchRule? ruleSearch;
  final LegadoBookInfoRule? ruleBookInfo;
  final LegadoTocRule? ruleToc;
  final LegadoContentRule? ruleContent;
  final LegadoExploreRule? ruleExplore;

  bool get isTextSource => bookSourceType == 0;
  bool get hasSearch =>
      isTextSource &&
      searchUrl != null &&
      searchUrl!.trim().isNotEmpty &&
      ruleSearch?.bookList?.trim().isNotEmpty == true;

  Map<String, Object?> toJsMap() => {
    'bookSourceUrl': bookSourceUrl,
    'bookSourceName': bookSourceName,
    'bookSourceGroup': bookSourceGroup ?? '',
    'bookSourceComment': bookSourceComment ?? '',
    'loginUrl': loginUrl ?? '',
    'header': header ?? '',
    'jsLib': jsLib ?? '',
  };

  Map<String, String> get parsedHeaders {
    final raw = header?.trim();
    if (raw == null || raw.isEmpty) return const {};
    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return {
            for (final entry in decoded.entries)
              if (entry.key != null && entry.value != null)
                entry.key.toString().trim(): entry.value.toString().trim(),
          };
        }
      } on FormatException {
        // Fall back to line-based parsing.
      }
    }
    final result = <String, String>{};
    for (final line in raw.split(RegExp(r'[\r\n]+'))) {
      final sep = line.indexOf(':');
      if (sep <= 0) continue;
      final key = line.substring(0, sep).trim();
      final val = line.substring(sep + 1).trim();
      if (key.isNotEmpty) result[key] = val;
    }
    return result;
  }

  LegadoBookSource copyWith({
    String? bookSourceUrl,
    String? bookSourceName,
    String? bookSourceGroup,
    int? bookSourceType,
    String? bookSourceComment,
    bool? enabled,
    bool? enabledCookieJar,
    int? customOrder,
    String? header,
    String? loginUrl,
    String? jsLib,
    String? concurrentRate,
    String? searchUrl,
    String? exploreUrl,
    String? bookUrlPattern,
    int? lastUpdateTime,
    LegadoSearchRule? ruleSearch,
    LegadoBookInfoRule? ruleBookInfo,
    LegadoTocRule? ruleToc,
    LegadoContentRule? ruleContent,
    LegadoExploreRule? ruleExplore,
  }) => LegadoBookSource(
    bookSourceUrl: bookSourceUrl ?? this.bookSourceUrl,
    bookSourceName: bookSourceName ?? this.bookSourceName,
    bookSourceGroup: bookSourceGroup ?? this.bookSourceGroup,
    bookSourceType: bookSourceType ?? this.bookSourceType,
    bookSourceComment: bookSourceComment ?? this.bookSourceComment,
    enabled: enabled ?? this.enabled,
    enabledCookieJar: enabledCookieJar ?? this.enabledCookieJar,
    customOrder: customOrder ?? this.customOrder,
    header: header ?? this.header,
    loginUrl: loginUrl ?? this.loginUrl,
    jsLib: jsLib ?? this.jsLib,
    concurrentRate: concurrentRate ?? this.concurrentRate,
    searchUrl: searchUrl ?? this.searchUrl,
    exploreUrl: exploreUrl ?? this.exploreUrl,
    bookUrlPattern: bookUrlPattern ?? this.bookUrlPattern,
    lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
    ruleSearch: ruleSearch ?? this.ruleSearch,
    ruleBookInfo: ruleBookInfo ?? this.ruleBookInfo,
    ruleToc: ruleToc ?? this.ruleToc,
    ruleContent: ruleContent ?? this.ruleContent,
    ruleExplore: ruleExplore ?? this.ruleExplore,
  );

  factory LegadoBookSource.fromJson(Map<String, dynamic> json) {
    final url = _asNullableString(json['bookSourceUrl'])?.trim() ?? '';
    if (url.isEmpty) {
      throw const FormatException('书源缺少 bookSourceUrl');
    }
    final rawName = _asNullableString(json['bookSourceName'])?.trim() ?? '';
    final searchMap = _asRuleMap(json['ruleSearch']);
    final infoMap = _asRuleMap(json['ruleBookInfo']);
    final tocMap = _asRuleMap(json['ruleToc']);
    final contentMap = _asRuleMap(json['ruleContent']);
    final exploreMap = _asRuleMap(json['ruleExplore']);
    final rawHeader = json['header'];
    final headerText = rawHeader is Map
        ? jsonEncode(rawHeader)
        : _asNullableString(rawHeader);
    return LegadoBookSource(
      bookSourceUrl: url,
      bookSourceName: rawName.isEmpty ? url : rawName,
      bookSourceGroup: _asNullableString(json['bookSourceGroup'])?.trim(),
      bookSourceType: _asInt(json['bookSourceType']),
      bookSourceComment: _asNullableString(json['bookSourceComment']),
      enabled: _asBool(json['enabled'] ?? json['enable'], fallback: true),
      enabledCookieJar: _asBool(json['enabledCookieJar'], fallback: true),
      customOrder: _asInt(json['customOrder']),
      header: headerText,
      loginUrl: _asNullableString(json['loginUrl'])?.trim(),
      jsLib: _asNullableString(json['jsLib']),
      concurrentRate: _asNullableString(json['concurrentRate'])?.trim(),
      searchUrl: _asNullableString(json['searchUrl']),
      exploreUrl: _asNullableString(json['exploreUrl']),
      bookUrlPattern: _asNullableString(json['bookUrlPattern']),
      lastUpdateTime: _asInt(json['lastUpdateTime']),
      ruleSearch: searchMap == null
          ? null
          : LegadoSearchRule.fromJson(searchMap),
      ruleBookInfo: infoMap == null
          ? null
          : LegadoBookInfoRule.fromJson(infoMap),
      ruleToc: tocMap == null ? null : LegadoTocRule.fromJson(tocMap),
      ruleContent: contentMap == null
          ? null
          : LegadoContentRule.fromJson(contentMap),
      ruleExplore: exploreMap == null
          ? null
          : LegadoExploreRule.fromJson(exploreMap),
    );
  }

  Map<String, Object?> toJson() => {
    'bookSourceUrl': bookSourceUrl,
    'bookSourceName': bookSourceName,
    if (bookSourceGroup != null && bookSourceGroup!.isNotEmpty)
      'bookSourceGroup': bookSourceGroup,
    'bookSourceType': bookSourceType,
    if (bookSourceComment != null && bookSourceComment!.isNotEmpty)
      'bookSourceComment': bookSourceComment,
    'enabled': enabled,
    if (!enabledCookieJar) 'enabledCookieJar': enabledCookieJar,
    'customOrder': customOrder,
    if (header != null && header!.isNotEmpty) 'header': header,
    if (loginUrl != null && loginUrl!.isNotEmpty) 'loginUrl': loginUrl,
    if (jsLib != null && jsLib!.isNotEmpty) 'jsLib': jsLib,
    if (concurrentRate != null && concurrentRate!.isNotEmpty)
      'concurrentRate': concurrentRate,
    if (searchUrl != null && searchUrl!.isNotEmpty) 'searchUrl': searchUrl,
    if (exploreUrl != null && exploreUrl!.isNotEmpty) 'exploreUrl': exploreUrl,
    if (bookUrlPattern != null && bookUrlPattern!.isNotEmpty)
      'bookUrlPattern': bookUrlPattern,
    if (lastUpdateTime > 0) 'lastUpdateTime': lastUpdateTime,
    if (ruleSearch != null) 'ruleSearch': ruleSearch!.toJson(),
    if (ruleBookInfo != null) 'ruleBookInfo': ruleBookInfo!.toJson(),
    if (ruleToc != null) 'ruleToc': ruleToc!.toJson(),
    if (ruleContent != null) 'ruleContent': ruleContent!.toJson(),
    if (ruleExplore != null) 'ruleExplore': ruleExplore!.toJson(),
  };

  static List<LegadoBookSource> parseList(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('书源内容为空');
    }
    final decoded = jsonDecode(trimmed);
    final items = <Object?>[];
    if (decoded is List) {
      items.addAll(decoded);
    } else if (decoded is Map) {
      if (decoded['bookSourceUrl'] != null) {
        items.add(decoded);
      } else if (decoded['sources'] is List) {
        items.addAll(decoded['sources'] as List);
      } else if (decoded['data'] is List) {
        items.addAll(decoded['data'] as List);
      } else {
        throw const FormatException('未识别的书源 JSON 结构');
      }
    } else {
      throw const FormatException('书源 JSON 必须是对象或数组');
    }

    final parsed = <LegadoBookSource>[];
    for (final item in items) {
      if (item is! Map) continue;
      final normalized = {
        for (final entry in item.entries) entry.key.toString(): entry.value,
      };
      try {
        parsed.add(LegadoBookSource.fromJson(normalized));
      } on FormatException {
        // Skip invalid individual entries when batch importing.
      }
    }
    if (parsed.isEmpty) {
      throw const FormatException('未找到有效的书源条目（需包含 bookSourceUrl）');
    }
    return parsed;
  }
}

/// Parses `legado://import/...` or `yuedu://import/...` deep links into
/// `{kind: 'bookSource'|'rssSource'|'auto', url: 'https://...'}`.
({String kind, String url})? unwrapLegadoImportUrl(String raw) {
  final trimmed = raw.trim();
  final lower = trimmed.toLowerCase();
  if (!lower.startsWith('legado://') && !lower.startsWith('yuedu://')) {
    return null;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  final src = uri.queryParameters['src']?.trim() ?? '';
  if (src.isEmpty) return null;
  final path = '${uri.host}${uri.path}'.toLowerCase();
  final kind = path.contains('rsssource')
      ? 'rssSource'
      : path.contains('booksource')
      ? 'bookSource'
      : 'auto';
  return (kind: kind, url: src);
}

/// Inspects JSON text to detect whether it contains book sources or RSS sources.
String detectLegadoJsonKind(String rawJson) {
  final trimmed = rawJson.trim();
  if (trimmed.isEmpty) return 'unknown';
  try {
    final decoded = jsonDecode(trimmed);
    final items = <Object?>[];
    if (decoded is List) {
      items.addAll(decoded);
    } else if (decoded is Map) {
      if (decoded['bookSourceUrl'] != null || decoded['sourceUrl'] != null) {
        items.add(decoded);
      } else if (decoded['sources'] is List) {
        items.addAll(decoded['sources'] as List);
      } else if (decoded['data'] is List) {
        items.addAll(decoded['data'] as List);
      }
    }
    for (final item in items) {
      if (item is! Map) continue;
      if (item['bookSourceUrl'] != null &&
          item['bookSourceUrl'].toString().trim().isNotEmpty) {
        return 'bookSource';
      }
      if (item['sourceUrl'] != null &&
          item['sourceUrl'].toString().trim().isNotEmpty) {
        return 'rssSource';
      }
    }
  } on FormatException {
    return 'unknown';
  }
  return 'unknown';
}

const String sampleLegadoBookSourceTemplate = '''[
  {
    "bookSourceUrl": "https://example.com",
    "bookSourceName": "示例书源（请修改为实际站点）",
    "bookSourceGroup": "Legado",
    "bookSourceType": 0,
    "bookSourceComment": "标准 Legado v3 书源模板，支持 Jsoup/CSS/JSONPath/XPath 与 ##正则##替换",
    "enabled": true,
    "customOrder": 0,
    "header": "{\\"User-Agent\\": \\"Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36\\"}",
    "searchUrl": "/search?q={{key}}&page={{page}}",
    "ruleSearch": {
      "bookList": "class.book-list@tag.li",
      "name": "tag.a.0@text",
      "author": "class.author.0@text",
      "intro": "class.intro.0@text",
      "kind": "class.kind.0@text",
      "lastChapter": "class.last.0@text",
      "coverUrl": "tag.img.0@src",
      "bookUrl": "tag.a.0@href"
    },
    "ruleBookInfo": {
      "name": "class.book-title.0@text",
      "author": "class.book-author.0@text",
      "intro": "id.intro@text",
      "coverUrl": "class.book-cover.0@tag.img.0@src",
      "tocUrl": "class.toc-link.0@href"
    },
    "ruleToc": {
      "chapterList": "id.chapter-list@tag.a",
      "chapterName": "text",
      "chapterUrl": "href",
      "nextTocUrl": "class.next-page.0@href"
    },
    "ruleContent": {
      "content": "id.content@html",
      "nextContentUrl": "class.next-chapter.0@href",
      "replaceRegex": "##广告.*?\\\\n##"
    }
  }
]''';
