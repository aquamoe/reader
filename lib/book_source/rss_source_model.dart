import 'dart:convert';

String? _rssNullableString(Object? value) {
  if (value == null) return null;
  if (value is String) return value;
  return value.toString();
}

int _rssInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

bool _rssBool(Object? value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final lower = value.trim().toLowerCase();
    if (lower == 'true' || lower == '1' || lower == 'yes') return true;
    if (lower == 'false' || lower == '0' || lower == 'no') return false;
  }
  return fallback;
}

class RssSortTab {
  const RssSortTab({required this.name, required this.url});

  final String name;
  final String url;
}

class RssArticle {
  const RssArticle({
    required this.title,
    required this.link,
    this.pubDate,
    this.description,
    this.image,
    this.content,
  });

  final String title;
  final String link;
  final String? pubDate;
  final String? description;
  final String? image;
  final String? content;
}

class LegadoRssSource {
  const LegadoRssSource({
    required this.sourceUrl,
    required this.sourceName,
    this.sourceIcon,
    this.sourceGroup,
    this.sourceComment,
    this.enabled = true,
    this.singleUrl = false,
    this.customOrder = 0,
    this.header,
    this.sortUrl,
    this.loginUrl,
    this.ruleArticles,
    this.ruleNextPage,
    this.ruleTitle,
    this.rulePubDate,
    this.ruleDescription,
    this.ruleImage,
    this.ruleLink,
    this.ruleContent,
    this.lastUpdateTime = 0,
  });

  final String sourceUrl;
  final String sourceName;
  final String? sourceIcon;
  final String? sourceGroup;
  final String? sourceComment;
  final bool enabled;
  final bool singleUrl;
  final int customOrder;
  final String? header;
  final String? sortUrl;
  final String? loginUrl;
  final String? ruleArticles;
  final String? ruleNextPage;
  final String? ruleTitle;
  final String? rulePubDate;
  final String? ruleDescription;
  final String? ruleImage;
  final String? ruleLink;
  final String? ruleContent;
  final int lastUpdateTime;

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
        // Fall through to line-based header parsing.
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

  List<RssSortTab> get sortTabs {
    final raw = sortUrl?.trim();
    if (raw == null || raw.isEmpty) return const [];
    final tabs = <RssSortTab>[];
    if (raw.startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is Map) {
              final title = _rssNullableString(entry['title'])?.trim() ?? '';
              final url = _rssNullableString(entry['url'])?.trim() ?? '';
              if (url.isNotEmpty) {
                tabs.add(
                  RssSortTab(name: title.isEmpty ? url : title, url: url),
                );
              }
            }
          }
          return tabs;
        }
      } on FormatException {
        // Fall through to line syntax.
      }
    }
    for (final segment in raw.split(RegExp(r'[\r\n&]+'))) {
      final clean = segment.trim();
      if (clean.isEmpty) continue;
      final sep = clean.indexOf('::');
      if (sep >= 0) {
        final title = clean.substring(0, sep).trim();
        final url = clean.substring(sep + 2).trim();
        if (url.isNotEmpty && !url.startsWith('<js>')) {
          tabs.add(RssSortTab(name: title.isEmpty ? url : title, url: url));
        }
      } else if (!clean.startsWith('<js>')) {
        tabs.add(RssSortTab(name: '默认', url: clean));
      }
    }
    return tabs;
  }

  LegadoRssSource copyWith({
    String? sourceUrl,
    String? sourceName,
    String? sourceIcon,
    String? sourceGroup,
    String? sourceComment,
    bool? enabled,
    bool? singleUrl,
    int? customOrder,
    String? header,
    String? sortUrl,
    String? loginUrl,
    String? ruleArticles,
    String? ruleNextPage,
    String? ruleTitle,
    String? rulePubDate,
    String? ruleDescription,
    String? ruleImage,
    String? ruleLink,
    String? ruleContent,
    int? lastUpdateTime,
  }) => LegadoRssSource(
    sourceUrl: sourceUrl ?? this.sourceUrl,
    sourceName: sourceName ?? this.sourceName,
    sourceIcon: sourceIcon ?? this.sourceIcon,
    sourceGroup: sourceGroup ?? this.sourceGroup,
    sourceComment: sourceComment ?? this.sourceComment,
    enabled: enabled ?? this.enabled,
    singleUrl: singleUrl ?? this.singleUrl,
    customOrder: customOrder ?? this.customOrder,
    header: header ?? this.header,
    sortUrl: sortUrl ?? this.sortUrl,
    loginUrl: loginUrl ?? this.loginUrl,
    ruleArticles: ruleArticles ?? this.ruleArticles,
    ruleNextPage: ruleNextPage ?? this.ruleNextPage,
    ruleTitle: ruleTitle ?? this.ruleTitle,
    rulePubDate: rulePubDate ?? this.rulePubDate,
    ruleDescription: ruleDescription ?? this.ruleDescription,
    ruleImage: ruleImage ?? this.ruleImage,
    ruleLink: ruleLink ?? this.ruleLink,
    ruleContent: ruleContent ?? this.ruleContent,
    lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
  );

  factory LegadoRssSource.fromJson(Map<String, dynamic> json) {
    final url = _rssNullableString(json['sourceUrl'])?.trim() ?? '';
    if (url.isEmpty) {
      throw const FormatException('订阅源缺少 sourceUrl');
    }
    final rawName = _rssNullableString(json['sourceName'])?.trim() ?? '';
    final rawHeader = json['header'];
    final headerText = rawHeader is Map
        ? jsonEncode(rawHeader)
        : _rssNullableString(rawHeader);
    return LegadoRssSource(
      sourceUrl: url,
      sourceName: rawName.isEmpty ? url : rawName,
      sourceIcon: _rssNullableString(json['sourceIcon'])?.trim(),
      sourceGroup: _rssNullableString(json['sourceGroup'])?.trim(),
      sourceComment: _rssNullableString(json['sourceComment']),
      enabled: _rssBool(json['enabled'] ?? json['enable'], fallback: true),
      singleUrl: _rssBool(json['singleUrl'], fallback: false),
      customOrder: _rssInt(json['customOrder']),
      header: headerText,
      sortUrl: _rssNullableString(json['sortUrl']),
      loginUrl: _rssNullableString(json['loginUrl'])?.trim(),
      ruleArticles: _rssNullableString(json['ruleArticles']),
      ruleNextPage: _rssNullableString(json['ruleNextPage']),
      ruleTitle: _rssNullableString(json['ruleTitle']),
      rulePubDate: _rssNullableString(json['rulePubDate']),
      ruleDescription: _rssNullableString(json['ruleDescription']),
      ruleImage: _rssNullableString(json['ruleImage']),
      ruleLink: _rssNullableString(json['ruleLink']),
      ruleContent: _rssNullableString(json['ruleContent']),
      lastUpdateTime: _rssInt(json['lastUpdateTime']),
    );
  }

  Map<String, Object?> toJson() => {
    'sourceUrl': sourceUrl,
    'sourceName': sourceName,
    if (sourceIcon != null && sourceIcon!.isNotEmpty) 'sourceIcon': sourceIcon,
    if (sourceGroup != null && sourceGroup!.isNotEmpty)
      'sourceGroup': sourceGroup,
    if (sourceComment != null && sourceComment!.isNotEmpty)
      'sourceComment': sourceComment,
    'enabled': enabled,
    if (singleUrl) 'singleUrl': singleUrl,
    'customOrder': customOrder,
    if (header != null && header!.isNotEmpty) 'header': header,
    if (sortUrl != null && sortUrl!.isNotEmpty) 'sortUrl': sortUrl,
    if (loginUrl != null && loginUrl!.isNotEmpty) 'loginUrl': loginUrl,
    if (ruleArticles != null && ruleArticles!.isNotEmpty)
      'ruleArticles': ruleArticles,
    if (ruleNextPage != null && ruleNextPage!.isNotEmpty)
      'ruleNextPage': ruleNextPage,
    if (ruleTitle != null && ruleTitle!.isNotEmpty) 'ruleTitle': ruleTitle,
    if (rulePubDate != null && rulePubDate!.isNotEmpty)
      'rulePubDate': rulePubDate,
    if (ruleDescription != null && ruleDescription!.isNotEmpty)
      'ruleDescription': ruleDescription,
    if (ruleImage != null && ruleImage!.isNotEmpty) 'ruleImage': ruleImage,
    if (ruleLink != null && ruleLink!.isNotEmpty) 'ruleLink': ruleLink,
    if (ruleContent != null && ruleContent!.isNotEmpty)
      'ruleContent': ruleContent,
    if (lastUpdateTime > 0) 'lastUpdateTime': lastUpdateTime,
  };

  static List<LegadoRssSource> parseList(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('订阅源内容为空');
    }
    final decoded = jsonDecode(trimmed);
    final items = <Object?>[];
    if (decoded is List) {
      items.addAll(decoded);
    } else if (decoded is Map) {
      if (decoded['sourceUrl'] != null) {
        items.add(decoded);
      } else if (decoded['sources'] is List) {
        items.addAll(decoded['sources'] as List);
      } else if (decoded['data'] is List) {
        items.addAll(decoded['data'] as List);
      } else {
        throw const FormatException('未识别的订阅源 JSON 结构');
      }
    } else {
      throw const FormatException('订阅源 JSON 必须是对象或数组');
    }

    final parsed = <LegadoRssSource>[];
    for (final item in items) {
      if (item is! Map) continue;
      final normalized = {
        for (final entry in item.entries) entry.key.toString(): entry.value,
      };
      try {
        parsed.add(LegadoRssSource.fromJson(normalized));
      } on FormatException {
        // Skip invalid individual entry when batch importing.
      }
    }
    if (parsed.isEmpty) {
      throw const FormatException('未找到有效的订阅源条目（需包含 sourceUrl）');
    }
    return parsed;
  }
}

const String sampleLegadoRssSourceTemplate = '''[
  {
    "sourceUrl": "https://example.com/rss.xml",
    "sourceName": "示例订阅源（RSS / 网页源）",
    "sourceGroup": "资讯",
    "sourceComment": "支持标准 RSS/Atom XML、Legado 规则列表以及 singleUrl 内置网页浏览（自动捕获 legado:// 导入链接）",
    "enabled": true,
    "singleUrl": false,
    "customOrder": 0,
    "ruleArticles": "class.post-item",
    "ruleTitle": "tag.a.0@text",
    "ruleLink": "tag.a.0@href",
    "rulePubDate": "class.date.0@text",
    "ruleDescription": "class.summary.0@text",
    "ruleContent": "class.article-content@html"
  }
]''';
