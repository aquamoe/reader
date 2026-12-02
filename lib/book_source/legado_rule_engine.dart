import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../local_platform.dart';
import 'book_source_cookie_jar.dart';
import 'book_source_http.dart';
import 'book_source_model.dart';

class LegadoRuleContext {
  LegadoRuleContext({
    required this.rawBody,
    required this.baseUrl,
    dom.Document? document,
    this.element,
    Object? jsonValue,
    bool jsonParsed = false,
    Map<String, String>? vars,
    this.source,
    this.bookInfo,
    this.chapterInfo,
  }) : _document = document,
       _jsonValue = jsonValue,
       _jsonParsed = jsonParsed,
       vars = vars ?? <String, String>{};

  final String rawBody;
  final String baseUrl;
  final dom.Element? element;
  final Map<String, String> vars;
  final LegadoBookSource? source;
  final Map<String, Object?>? bookInfo;
  final Map<String, Object?>? chapterInfo;
  dom.Document? _document;
  Object? _jsonValue;
  bool _jsonParsed;

  Object? get jsonValue {
    if (_jsonParsed) return _jsonValue;
    _jsonParsed = true;
    final trimmed = rawBody.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        _jsonValue = jsonDecode(trimmed);
      } on FormatException {
        _jsonValue = null;
      }
    }
    return _jsonValue;
  }

  bool get isJson => jsonValue != null;

  bool get isHtml {
    if (element != null) return true;
    final trimmed = rawBody.trimLeft();
    return trimmed.startsWith('<') && !isJson;
  }

  dom.Document get document => _document ??= html_parser.parse(rawBody);

  dom.Element? get rootElement =>
      element ?? document.body ?? document.documentElement;

  LegadoRuleContext withElement(dom.Element el) => LegadoRuleContext(
    rawBody: el.outerHtml,
    baseUrl: baseUrl,
    document: _document,
    element: el,
    jsonParsed: true,
    vars: vars,
    source: source,
    bookInfo: bookInfo,
    chapterInfo: chapterInfo,
  );

  LegadoRuleContext withJson(Object? value) => LegadoRuleContext(
    rawBody: value is String ? value : jsonEncode(value),
    baseUrl: baseUrl,
    jsonValue: value,
    jsonParsed: true,
    vars: vars,
    source: source,
    bookInfo: bookInfo,
    chapterInfo: chapterInfo,
  );

  LegadoRuleContext withRaw(Object? value, {String? overrideBaseUrl}) {
    final targetBase = overrideBaseUrl ?? baseUrl;
    if (value is Map && value.containsKey('__html')) {
      final html = value['__html']?.toString() ?? '';
      final doc = html_parser.parse(html);
      final el = doc.body?.children.firstOrNull ?? doc.documentElement;
      return LegadoRuleContext(
        rawBody: html,
        baseUrl: targetBase,
        document: doc,
        element: el,
        jsonParsed: true,
        vars: vars,
        source: source,
        bookInfo: bookInfo,
        chapterInfo: chapterInfo,
      );
    }
    if (value is Map || value is List) {
      return LegadoRuleContext(
        rawBody: jsonEncode(value),
        baseUrl: targetBase,
        jsonValue: value,
        jsonParsed: true,
        vars: vars,
        source: source,
        bookInfo: bookInfo,
        chapterInfo: chapterInfo,
      );
    }
    final text = value?.toString() ?? '';
    return LegadoRuleContext(
      rawBody: text,
      baseUrl: targetBase,
      vars: vars,
      source: source,
      bookInfo: bookInfo,
      chapterInfo: chapterInfo,
    );
  }

  Object? toJsInput() {
    if (element != null) return {'__html': element!.outerHtml};
    return rawBody;
  }

  String get plainText {
    if (element != null) return element!.text.trim();
    if (isJson) {
      final v = jsonValue;
      if (v == null) return '';
      if (v is String) return v.trim();
      if (v is num || v is bool) return v.toString();
      return jsonEncode(v);
    }
    return rawBody.trim();
  }
}

abstract final class LegadoRuleEngine {
  static final _jsBlockPattern = RegExp(
    r'<js>[\s\S]*?</js>',
    caseSensitive: false,
  );
  static final _atJsPattern = RegExp(r'@js:[\s\S]*$', caseSensitive: false);

  static String _stripUnsupportedJs(String rule) {
    var cleaned = rule.replaceAll(_jsBlockPattern, '');
    cleaned = cleaned.replaceAll(_atJsPattern, '');
    return cleaned.trim();
  }

  static String _processPutAndGet(LegadoRuleContext ctx, String rule) {
    var out = rule;
    if (out.contains('@put:')) {
      out = out.replaceAllMapped(
        RegExp(r'@put:\s*\{([\s\S]*?)\}', caseSensitive: false),
        (match) {
          final inner = match.group(1)?.trim() ?? '';
          if (inner.startsWith('"') || inner.startsWith("'")) {
            try {
              final decoded = jsonDecode('{$inner}');
              if (decoded is Map) {
                for (final entry in decoded.entries) {
                  final k = entry.key.toString().trim();
                  final vRule = entry.value?.toString() ?? '';
                  if (k.isNotEmpty) {
                    ctx.vars[k] = selectString(ctx, vRule);
                  }
                }
                return '';
              }
            } on FormatException {
              // Fall through to comma/colon parsing.
            }
          }
          for (final item in inner.split(',')) {
            final sep = item.indexOf(':');
            if (sep <= 0) continue;
            final k = item
                .substring(0, sep)
                .trim()
                .replaceAll(RegExp(r'''^["']|["']$'''), '');
            final vRule = item
                .substring(sep + 1)
                .trim()
                .replaceAll(RegExp(r'''^["']|["']$'''), '');
            if (k.isNotEmpty) {
              ctx.vars[k] = selectString(ctx, vRule);
            }
          }
          return '';
        },
      );
    }
    if (out.contains('@get:')) {
      out = out.replaceAllMapped(
        RegExp(r'@get:\s*\{([^}]+)\}', caseSensitive: false),
        (match) {
          final k = match.group(1)!.trim().replaceAll(RegExp(r'''^["']|["']$'''), '');
          return ctx.vars[k] ?? '';
        },
      );
    }
    return out.trim();
  }

  static List<LegadoRuleContext> selectElements(
    LegadoRuleContext ctx,
    String? rawRule,
  ) {
    if (rawRule == null) return const [];
    var rule = _stripUnsupportedJs(rawRule);
    rule = _processPutAndGet(ctx, rule);
    if (rule.isEmpty) return const [];

    var reverse = false;
    if (rule.startsWith('-') && !rule.startsWith('--')) {
      reverse = true;
      rule = rule.substring(1).trim();
    }

    final (expr, _) = _splitRegexPart(rule);
    if (expr.isEmpty) return const [];

    List<LegadoRuleContext> items;
    // Handle || (first non-empty)
    final orParts = _splitCombinator(expr, '||');
    if (orParts.length > 1) {
      items = const [];
      for (final part in orParts) {
        final found = selectElements(ctx, part);
        if (found.isNotEmpty) {
          items = found;
          break;
        }
      }
    } else {
      // Handle %% (interleave)
      final modParts = _splitCombinator(expr, '%%');
      if (modParts.length > 1) {
        final lists = [for (final part in modParts) selectElements(ctx, part)];
        items = _interleave(lists);
      } else {
        // Handle && (concat)
        final andParts = _splitCombinator(expr, '&&');
        if (andParts.length > 1) {
          items = [
            for (final part in andParts) ...selectElements(ctx, part),
          ];
        } else {
          items = _evaluateElementExpr(ctx, expr);
        }
      }
    }

    if (reverse && items.length > 1) {
      return items.reversed.toList();
    }
    return items;
  }

  static String selectString(
    LegadoRuleContext ctx,
    String? rawRule, {
    bool isUrl = false,
  }) {
    final values = selectStrings(ctx, rawRule, isUrl: isUrl);
    if (values.isEmpty) return '';
    if (isUrl) return values.first;
    return values.join('\n').trim();
  }

  static List<String> selectStrings(
    LegadoRuleContext ctx,
    String? rawRule, {
    bool isUrl = false,
  }) {
    if (rawRule == null) return const [];
    var rule = _stripUnsupportedJs(rawRule);
    rule = _processPutAndGet(ctx, rule);
    if (rule.isEmpty) return const [];

    final (expr, regexSpec) = _splitRegexPart(rule);

    List<String> rawValues;
    if (expr.contains('{{') && expr.contains('}}')) {
      final interpolated = _evaluateTemplate(ctx, expr);
      rawValues = interpolated.trim().isEmpty
          ? const []
          : [interpolated.trim()];
    } else {
      rawValues = _evalStringCombinators(ctx, expr);
    }

    final processed = <String>[];
    for (final item in rawValues) {
      var value = _applyRegexSpec(item, regexSpec).trim();
      if (value.isEmpty) continue;
      if (isUrl) {
        value = BookSourceHttp.resolveUrl(ctx.baseUrl, value);
        if (value.isEmpty) continue;
      }
      processed.add(value);
    }
    return processed;
  }

  static List<String> _evalStringCombinators(
    LegadoRuleContext ctx,
    String expr,
  ) {
    if (expr.isEmpty) return const [];

    final orParts = _splitCombinator(expr, '||');
    if (orParts.length > 1) {
      for (final part in orParts) {
        final found = _evalStringCombinators(ctx, part);
        if (found.any((v) => v.trim().isNotEmpty)) {
          return found;
        }
      }
      return const [];
    }

    final modParts = _splitCombinator(expr, '%%');
    if (modParts.length > 1) {
      final lists = [
        for (final part in modParts) _evalStringCombinators(ctx, part),
      ];
      return _interleave(lists);
    }

    final andParts = _splitCombinator(expr, '&&');
    if (andParts.length > 1) {
      final joined = <String>[];
      for (final part in andParts) {
        joined.addAll(_evalStringCombinators(ctx, part));
      }
      return joined;
    }

    return _evaluateStringExpr(ctx, expr);
  }

  static String _evaluateTemplate(LegadoRuleContext ctx, String template) {
    return template.replaceAllMapped(RegExp(r'\{\{([\s\S]*?)\}\}'), (match) {
      final inner = match.group(1)?.trim() ?? '';
      if (inner.isEmpty) return '';
      return selectString(ctx, inner);
    });
  }

  static List<T> _interleave<T>(List<List<T>> lists) {
    var maxLen = 0;
    for (final list in lists) {
      if (list.length > maxLen) maxLen = list.length;
    }
    final out = <T>[];
    for (var i = 0; i < maxLen; i++) {
      for (final list in lists) {
        if (i < list.length) out.add(list[i]);
      }
    }
    return out;
  }

  static (String expr, String? regexSpec) _splitRegexPart(String rule) {
    // Split on first '##' that is outside brackets/quotes.
    var bracketDepth = 0;
    var parenDepth = 0;
    String? quote;
    for (var i = 0; i < rule.length - 1; i++) {
      final ch = rule[i];
      if (quote != null) {
        if (ch == quote && (i == 0 || rule[i - 1] != '\\')) {
          quote = null;
        }
        continue;
      }
      if (ch == '\'' || ch == '"') {
        quote = ch;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (ch == '(') {
        parenDepth++;
      } else if (ch == ')' && parenDepth > 0) {
        parenDepth--;
      } else if (bracketDepth == 0 &&
          parenDepth == 0 &&
          ch == '#' &&
          rule[i + 1] == '#') {
        return (rule.substring(0, i).trim(), rule.substring(i).trim());
      }
    }
    return (rule.trim(), null);
  }

  static String _applyRegexSpec(String input, String? spec) {
    if (spec == null || spec.isEmpty || !spec.startsWith('##')) {
      return input;
    }
    var rest = spec.substring(2);
    final firstOnly = rest.endsWith('###');
    if (firstOnly) {
      rest = rest.substring(0, rest.length - 3);
    }
    final sep = rest.indexOf('##');
    final patternStr = sep >= 0 ? rest.substring(0, sep) : rest;
    final replacement = sep >= 0 ? rest.substring(sep + 2) : '';
    if (patternStr.isEmpty) return input;
    try {
      final regex = RegExp(patternStr, dotAll: true);
      if (firstOnly) {
        return input.replaceFirstMapped(
          regex,
          (m) => _expandReplacement(replacement, m),
        );
      }
      return input.replaceAllMapped(
        regex,
        (m) => _expandReplacement(replacement, m),
      );
    } on FormatException {
      return input;
    }
  }

  static String _expandReplacement(String template, Match match) {
    if (!template.contains(r'$')) return template;
    return template.replaceAllMapped(RegExp(r'\$(\d+)'), (m) {
      final idx = int.tryParse(m.group(1)!) ?? -1;
      if (idx >= 0 && idx <= match.groupCount) {
        return match.group(idx) ?? '';
      }
      return m.group(0)!;
    });
  }

  static List<String> _splitCombinator(String input, String op) {
    final parts = <String>[];
    var start = 0;
    var bracketDepth = 0;
    var parenDepth = 0;
    var braceDepth = 0;
    String? quote;

    for (var i = 0; i <= input.length - op.length; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote && (i == 0 || input[i - 1] != '\\')) {
          quote = null;
        }
        continue;
      }
      if (ch == '\'' || ch == '"') {
        quote = ch;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (ch == '(') {
        parenDepth++;
      } else if (ch == ')' && parenDepth > 0) {
        parenDepth--;
      } else if (ch == '{') {
        braceDepth++;
      } else if (ch == '}' && braceDepth > 0) {
        braceDepth--;
      } else if (bracketDepth == 0 &&
          parenDepth == 0 &&
          braceDepth == 0 &&
          input.startsWith(op, i)) {
        parts.add(input.substring(start, i).trim());
        i += op.length - 1;
        start = i + 1;
      }
    }
    parts.add(input.substring(start).trim());
    return parts.where((p) => p.isNotEmpty).toList();
  }

  static List<LegadoRuleContext> _evaluateElementExpr(
    LegadoRuleContext ctx,
    String expr,
  ) {
    final trimmed = expr.trim();
    if (trimmed.isEmpty) return const [];

    if (trimmed.startsWith('@json:')) {
      final values = _evalJsonPath(ctx.jsonValue, trimmed.substring(6).trim());
      return [for (final v in values) ctx.withJson(v)];
    }
    if (trimmed.startsWith(r'$.') || trimmed.startsWith(r'$[')) {
      final values = _evalJsonPath(ctx.jsonValue, trimmed);
      return [for (final v in values) ctx.withJson(v)];
    }

    if (trimmed.startsWith('@XPath:') || trimmed.startsWith('@xpath:')) {
      final nodes = _evalXPathElements(
        ctx.rootElement,
        trimmed.substring(7).trim(),
      );
      return [for (final el in nodes) ctx.withElement(el)];
    }
    if (trimmed.startsWith('/')) {
      final nodes = _evalXPathElements(ctx.rootElement, trimmed);
      return [for (final el in nodes) ctx.withElement(el)];
    }

    if (trimmed.startsWith('@css:') || trimmed.startsWith('@CSS:')) {
      final selector = _stripCssTerminal(trimmed.substring(5).trim()).selector;
      final root = ctx.rootElement;
      if (root == null || selector.isEmpty) return const [];
      try {
        return [
          for (final el in root.querySelectorAll(selector)) ctx.withElement(el),
        ];
      } on FormatException {
        return const [];
      }
    }

    // Jsoup default chained rules separated by '@'
    final root = ctx.rootElement;
    if (root == null) return const [];
    final segments = _splitAtChain(trimmed);
    var current = <dom.Element>[root];
    for (final segment in segments) {
      if (_isExtractorToken(segment)) break;
      current = _stepJsoupElements(current, segment);
      if (current.isEmpty) return const [];
    }
    return [for (final el in current) ctx.withElement(el)];
  }

  static List<String> _evaluateStringExpr(LegadoRuleContext ctx, String expr) {
    final trimmed = expr.trim();
    if (trimmed.isEmpty) return const [];

    if (trimmed.startsWith(':')) {
      final pattern = trimmed.substring(1);
      if (pattern.isEmpty) return const [];
      try {
        final regex = RegExp(pattern, dotAll: true);
        final out = <String>[];
        for (final match in regex.allMatches(ctx.rawBody)) {
          final extracted =
              match.groupCount >= 1 ? (match.group(1) ?? '') : match.group(0)!;
          if (extracted.trim().isNotEmpty) out.add(extracted.trim());
        }
        return out;
      } on FormatException {
        return const [];
      }
    }

    if (trimmed.startsWith('@json:')) {
      return _jsonValuesToStrings(
        _evalJsonPath(ctx.jsonValue, trimmed.substring(6).trim()),
      );
    }
    if (trimmed.startsWith(r'$.') || trimmed.startsWith(r'$[')) {
      return _jsonValuesToStrings(_evalJsonPath(ctx.jsonValue, trimmed));
    }

    if (trimmed.startsWith('@XPath:') || trimmed.startsWith('@xpath:')) {
      return _evalXPathStrings(ctx.rootElement, trimmed.substring(7).trim());
    }
    if (trimmed.startsWith('/')) {
      return _evalXPathStrings(ctx.rootElement, trimmed);
    }

    if (trimmed.startsWith('@css:') || trimmed.startsWith('@CSS:')) {
      final spec = _stripCssTerminal(trimmed.substring(5).trim());
      final root = ctx.rootElement;
      if (root == null) return const [];
      final nodes = spec.selector.isEmpty
          ? [root]
          : _safeQuerySelectorAll(root, spec.selector);
      return _extractFromElements(nodes, spec.extractor);
    }

    // Jsoup default chained rules
    final root = ctx.rootElement;
    if (root == null) {
      return ctx.plainText.isEmpty ? const [] : [ctx.plainText];
    }

    final segments = _splitAtChain(trimmed);
    if (segments.isEmpty) return const [];

    var extractor = 'text';
    var elementSegments = segments;
    if (segments.length == 1 && _isExtractorToken(segments.first)) {
      extractor = segments.first;
      elementSegments = const [];
    } else if (_isExtractorToken(segments.last)) {
      extractor = segments.last;
      elementSegments = segments.sublist(0, segments.length - 1);
    }

    var current = <dom.Element>[root];
    for (final segment in elementSegments) {
      current = _stepJsoupElements(current, segment);
      if (current.isEmpty) return const [];
    }
    return _extractFromElements(current, extractor);
  }

  static ({String selector, String extractor}) _stripCssTerminal(String raw) {
    final idx = raw.lastIndexOf('@');
    if (idx <= 0) return (selector: raw, extractor: 'text');
    final tail = raw.substring(idx + 1).trim();
    if (_isExtractorToken(tail)) {
      return (selector: raw.substring(0, idx).trim(), extractor: tail);
    }
    return (selector: raw, extractor: 'text');
  }

  static List<String> _splitAtChain(String input) {
    final parts = <String>[];
    var start = 0;
    var bracketDepth = 0;
    var parenDepth = 0;
    String? quote;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote && (i == 0 || input[i - 1] != '\\')) quote = null;
        continue;
      }
      if (ch == '\'' || ch == '"') {
        quote = ch;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (ch == '(') {
        parenDepth++;
      } else if (ch == ')' && parenDepth > 0) {
        parenDepth--;
      } else if (ch == '@' && bracketDepth == 0 && parenDepth == 0) {
        parts.add(input.substring(start, i).trim());
        start = i + 1;
      }
    }
    parts.add(input.substring(start).trim());
    return parts.where((e) => e.isNotEmpty).toList();
  }

  static bool _isExtractorToken(String token) {
    final lower = token.trim().toLowerCase();
    if (lower.startsWith('class.') ||
        lower.startsWith('id.') ||
        lower.startsWith('tag.') ||
        lower.startsWith('text.') ||
        lower == 'children' ||
        lower.startsWith('children.') ||
        lower.startsWith('children[')) {
      return false;
    }
    if (const {
      'text',
      'textnodes',
      'owntext',
      'html',
      'all',
      'outerhtml',
      'href',
      'src',
      'data-src',
      'data-original',
      'data-lazy-src',
      'content',
      'title',
      'alt',
      'value',
    }.contains(lower)) {
      return true;
    }
    return RegExp(r'^[a-zA-Z_][a-zA-Z0-9_-]*$').hasMatch(token.trim()) &&
        !_looksLikeHtmlTagWithoutPrefix(lower);
  }

  static bool _looksLikeHtmlTagWithoutPrefix(String lower) => const {
    'div',
    'span',
    'p',
    'a',
    'li',
    'ul',
    'ol',
    'dd',
    'dt',
    'dl',
    'tr',
    'td',
    'th',
    'table',
    'tbody',
    'section',
    'article',
    'header',
    'footer',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  }.contains(lower);

  static List<dom.Element> _safeQuerySelectorAll(
    dom.Element root,
    String selector,
  ) {
    final clean = selector.trim();
    if (clean.isEmpty) return const [];

    // Support Jsoup pseudo-selectors: :contains(x), :containsOwn(x), :eq(n), :gt(n), :lt(n), :first, :last.
    String? containsText;
    bool containsOwnOnly = false;
    int? eqIndex;
    int? gtIndex;
    int? ltIndex;
    var cssPart = clean;

    final pseudoPattern = RegExp(
      r':(containsOwn|contains|eq|gt|lt)\(([^)]*)\)|:(first|last)\b',
    );
    if (pseudoPattern.hasMatch(cssPart)) {
      cssPart = cssPart
          .replaceAllMapped(pseudoPattern, (m) {
            final fn = m.group(1) ?? m.group(3);
            final arg = (m.group(2) ?? '').trim().replaceAll(
              RegExp(r'''^["']|["']$'''),
              '',
            );
            switch (fn) {
              case 'contains':
                containsText = arg.toLowerCase();
              case 'containsOwn':
                containsText = arg.toLowerCase();
                containsOwnOnly = true;
              case 'eq':
                eqIndex = int.tryParse(arg);
              case 'gt':
                gtIndex = int.tryParse(arg);
              case 'lt':
                ltIndex = int.tryParse(arg);
              case 'first':
                eqIndex = 0;
              case 'last':
                eqIndex = -1;
            }
            return '';
          })
          .trim();
    }

    List<dom.Element> matched;
    if (cssPart.isEmpty) {
      matched = root.querySelectorAll('*');
    } else {
      try {
        final results = <dom.Element>[];
        // Include root itself if it matches under its parent (Java Jsoup semantics).
        final parent = root.parent;
        if (parent != null && !cssPart.contains(' ') && !cssPart.contains('>')) {
          try {
            if (parent.querySelectorAll(cssPart).contains(root)) {
              results.add(root);
            }
          } catch (_) {}
        }
        for (final el in root.querySelectorAll(cssPart)) {
          if (!results.contains(el)) results.add(el);
        }
        matched = results;
      } catch (_) {
        return const [];
      }
    }

    if (containsText != null && containsText!.isNotEmpty) {
      matched = matched.where((el) {
        final text = containsOwnOnly
            ? el.nodes
                  .whereType<dom.Text>()
                  .map((n) => n.text)
                  .join()
                  .toLowerCase()
            : el.text.toLowerCase();
        return text.contains(containsText!);
      }).toList();
    }
    if (eqIndex != null) {
      var idx = eqIndex!;
      if (idx < 0) idx += matched.length;
      return idx >= 0 && idx < matched.length ? [matched[idx]] : const [];
    }
    if (gtIndex != null) {
      return gtIndex! + 1 < matched.length
          ? matched.sublist((gtIndex! + 1).clamp(0, matched.length))
          : const [];
    }
    if (ltIndex != null) {
      return ltIndex! > 0
          ? matched.sublist(0, ltIndex!.clamp(0, matched.length))
          : const [];
    }
    return matched;
  }

  static List<dom.Element> _stepJsoupElements(
    List<dom.Element> parents,
    String segment,
  ) {
    final parsed = _parseJsoupSegment(segment);
    final collected = <dom.Element>[];

    for (final parent in parents) {
      List<dom.Element> matched;
      switch (parsed.kind) {
        case 'children':
          matched = parent.children;
        case 'id':
          final out = <dom.Element>[];
          if (parent.id == parsed.name) out.add(parent);
          for (final el in _safeQuerySelectorAll(
            parent,
            '#${_escapeCssIdent(parsed.name)}',
          )) {
            if (!out.contains(el)) out.add(el);
          }
          matched = out;
        case 'class':
          final classNames = parsed.name
              .trim()
              .split(RegExp(r'\s+'))
              .where((c) => c.isNotEmpty)
              .toList();
          final selector = classNames.map((c) => '.${_escapeCssIdent(c)}').join();
          if (selector.isEmpty) {
            matched = const [];
          } else {
            final out = <dom.Element>[];
            if (classNames.every(parent.classes.contains)) {
              out.add(parent);
            }
            for (final el in _safeQuerySelectorAll(parent, selector)) {
              if (!out.contains(el)) out.add(el);
            }
            matched = out;
          }
        case 'tag':
          final out = <dom.Element>[];
          if (parent.localName?.toLowerCase() == parsed.name.toLowerCase()) {
            out.add(parent);
          }
          for (final el in _safeQuerySelectorAll(parent, parsed.name)) {
            if (!out.contains(el)) out.add(el);
          }
          matched = out;
        case 'text':
          final target = parsed.name.toLowerCase();
          final out = <dom.Element>[];
          if (parent.text.toLowerCase().contains(target)) out.add(parent);
          for (final el in parent.querySelectorAll('*')) {
            if (el.text.toLowerCase().contains(target) && !out.contains(el)) {
              out.add(el);
            }
          }
          matched = out;
        default:
          matched = _safeQuerySelectorAll(parent, parsed.name);
      }

      if (parsed.indexSpec != null) {
        collected.addAll(_applyIndexSpec(matched, parsed.indexSpec!));
      } else {
        collected.addAll(matched);
      }
    }

    return collected;
  }

  static String _escapeCssIdent(String ident) =>
      ident.replaceAllMapped(RegExp(r'([^\w-])'), (m) => '\\${m.group(1)}');

  static ({String kind, String name, String? indexSpec}) _parseJsoupSegment(
    String raw,
  ) {
    var s = raw.trim();
    String? indexSpec;

    // Trailing [..] or ![..]
    final bracketMatch = RegExp(r'(!?\[[^\]]+\])$').firstMatch(s);
    if (bracketMatch != null) {
      indexSpec = bracketMatch.group(1);
      s = s.substring(0, bracketMatch.start).trim();
    } else {
      // Trailing .0, .-1, !0, !-1, !0:2
      final dotIndex = RegExp(r'(?:^|\.)(-?\d+)$').firstMatch(s);
      final bangIndex = RegExp(r'(![^.\s@]+)$').firstMatch(s);
      if (bangIndex != null) {
        indexSpec = bangIndex.group(1);
        s = s.substring(0, bangIndex.start).trim();
        if (s.endsWith('.')) s = s.substring(0, s.length - 1);
      } else if (dotIndex != null && s.contains('.')) {
        indexSpec = dotIndex.group(1);
        s = s.substring(0, s.length - indexSpec!.length);
        if (s.endsWith('.')) s = s.substring(0, s.length - 1);
      }
    }

    if (s == 'children') {
      return (kind: 'children', name: '', indexSpec: indexSpec);
    }
    for (final prefix in const ['class.', 'id.', 'tag.', 'text.']) {
      if (s.startsWith(prefix)) {
        return (
          kind: prefix.substring(0, prefix.length - 1),
          name: s.substring(prefix.length).trim(),
          indexSpec: indexSpec,
        );
      }
    }
    return (kind: 'css', name: s, indexSpec: indexSpec);
  }

  static List<dom.Element> _applyIndexSpec(
    List<dom.Element> items,
    String spec,
  ) {
    if (items.isEmpty) return const [];
    var s = spec.trim();
    final exclude = s.startsWith('!');
    if (exclude) s = s.substring(1).trim();
    if (s.startsWith('[') && s.endsWith(']')) {
      s = s.substring(1, s.length - 1).trim();
    }

    final selectedIndices = <int>{};
    for (final token in s.split(',')) {
      final part = token.trim();
      if (part.isEmpty) continue;
      if (part.contains(':')) {
        final bounds = part.split(':');
        final len = items.length;
        var start = int.tryParse(bounds[0].trim()) ?? 0;
        var end = bounds.length > 1 && bounds[1].trim().isNotEmpty
            ? (int.tryParse(bounds[1].trim()) ?? len)
            : len;
        final step = bounds.length > 2 && bounds[2].trim().isNotEmpty
            ? (int.tryParse(bounds[2].trim()) ?? 1)
            : 1;
        if (start < 0) start += len;
        if (end < 0) end += len;
        start = start.clamp(0, len);
        end = end.clamp(0, len);
        if (step > 0) {
          for (var i = start; i < end; i += step) {
            selectedIndices.add(i);
          }
        }
      } else {
        var idx = int.tryParse(part);
        if (idx == null) continue;
        if (idx < 0) idx += items.length;
        if (idx >= 0 && idx < items.length) {
          selectedIndices.add(idx);
        }
      }
    }

    if (exclude) {
      return [
        for (var i = 0; i < items.length; i++)
          if (!selectedIndices.contains(i)) items[i],
      ];
    }
    final ordered = selectedIndices.toList()..sort();
    return [for (final i in ordered) items[i]];
  }

  static List<String> _extractFromElements(
    List<dom.Element> elements,
    String extractor,
  ) {
    final lower = extractor.trim().toLowerCase();
    final out = <String>[];
    for (final el in elements) {
      switch (lower) {
        case 'text':
          final t = el.text.trim();
          if (t.isNotEmpty) out.add(t);
        case 'textnodes':
          final lines = <String>[
            for (final node in el.nodes)
              if (node is dom.Text && node.text.trim().isNotEmpty)
                node.text.trim(),
          ];
          if (lines.isNotEmpty) out.add(lines.join('\n'));
        case 'owntext':
          final own = StringBuffer();
          for (final node in el.nodes) {
            if (node is dom.Text) own.write(node.text);
          }
          final t = own.toString().trim();
          if (t.isNotEmpty) out.add(t);
        case 'html':
          final h = el.innerHtml.trim();
          if (h.isNotEmpty) out.add(h);
        case 'all':
        case 'outerhtml':
          final h = el.outerHtml.trim();
          if (h.isNotEmpty) out.add(h);
        default:
          final attr = el.attributes[extractor] ?? el.attributes[lower];
          if (attr != null && attr.trim().isNotEmpty) {
            out.add(attr.trim());
          }
      }
    }
    return out;
  }

  // -------------------- Pure-Dart JSONPath --------------------

  static List<Object?> _evalJsonPath(Object? root, String path) {
    if (root == null) return const [];
    var expr = path.trim();
    if (expr.isEmpty) return const [];
    if (expr == r'$') return [root];
    if (expr.startsWith(r'$')) expr = expr.substring(1);

    final tokens = _tokenizeJsonPath(expr);
    var current = <Object?>[root];
    for (final token in tokens) {
      final next = <Object?>[];
      if (token.recursive) {
        for (final node in current) {
          _collectRecursiveField(node, token.field!, next);
        }
      } else if (token.field != null) {
        for (final node in current) {
          if (node is Map && node.containsKey(token.field)) {
            next.add(node[token.field]);
          }
        }
      } else if (token.wildcard) {
        for (final node in current) {
          if (node is List) {
            next.addAll(node);
          } else if (node is Map) {
            next.addAll(node.values);
          }
        }
      } else if (token.slice != null) {
        final (start, end) = token.slice!;
        for (final node in current) {
          if (node is List) {
            final len = node.length;
            var s = start ?? 0;
            var e = end ?? len;
            if (s < 0) s += len;
            if (e < 0) e += len;
            s = s.clamp(0, len);
            e = e.clamp(0, len);
            if (s < e) next.addAll(node.sublist(s, e));
          }
        }
      } else if (token.index != null) {
        for (final node in current) {
          if (node is List) {
            var idx = token.index!;
            if (idx < 0) idx += node.length;
            if (idx >= 0 && idx < node.length) {
              next.add(node[idx]);
            }
          }
        }
      }
      current = next;
      if (current.isEmpty) break;
    }
    return current;
  }

  static void _collectRecursiveField(
    Object? node,
    String field,
    List<Object?> out,
  ) {
    if (node is Map) {
      if (node.containsKey(field)) out.add(node[field]);
      for (final value in node.values) {
        _collectRecursiveField(value, field, out);
      }
    } else if (node is List) {
      for (final item in node) {
        _collectRecursiveField(item, field, out);
      }
    }
  }

  static List<
    ({
      bool recursive,
      bool wildcard,
      String? field,
      int? index,
      (int?, int?)? slice,
    })
  >
  _tokenizeJsonPath(String expr) {
    final tokens =
        <
          ({
            bool recursive,
            bool wildcard,
            String? field,
            int? index,
            (int?, int?)? slice,
          })
        >[];
    var i = 0;
    while (i < expr.length) {
      if (expr.startsWith('..', i)) {
        i += 2;
        final start = i;
        while (i < expr.length && expr[i] != '.' && expr[i] != '[') {
          i++;
        }
        final name = expr.substring(start, i).trim();
        if (name.isNotEmpty) {
          tokens.add((
            recursive: true,
            wildcard: false,
            field: name,
            index: null,
            slice: null,
          ));
        }
        continue;
      }
      if (expr[i] == '.') {
        i++;
        final start = i;
        while (i < expr.length && expr[i] != '.' && expr[i] != '[') {
          i++;
        }
        final name = expr.substring(start, i).trim();
        if (name == '*') {
          tokens.add((
            recursive: false,
            wildcard: true,
            field: null,
            index: null,
            slice: null,
          ));
        } else if (name.isNotEmpty) {
          tokens.add((
            recursive: false,
            wildcard: false,
            field: name,
            index: null,
            slice: null,
          ));
        }
        continue;
      }
      if (expr[i] == '[') {
        final end = expr.indexOf(']', i + 1);
        if (end < 0) break;
        final inside = expr.substring(i + 1, end).trim();
        i = end + 1;
        if (inside == '*') {
          tokens.add((
            recursive: false,
            wildcard: true,
            field: null,
            index: null,
            slice: null,
          ));
        } else if ((inside.startsWith('\'') && inside.endsWith('\'')) ||
            (inside.startsWith('"') && inside.endsWith('"'))) {
          tokens.add((
            recursive: false,
            wildcard: false,
            field: inside.substring(1, inside.length - 1),
            index: null,
            slice: null,
          ));
        } else if (inside.contains(':')) {
          final parts = inside.split(':');
          final start = parts[0].trim().isEmpty
              ? null
              : int.tryParse(parts[0].trim());
          final stop = parts.length > 1 && parts[1].trim().isNotEmpty
              ? int.tryParse(parts[1].trim())
              : null;
          tokens.add((
            recursive: false,
            wildcard: false,
            field: null,
            index: null,
            slice: (start, stop),
          ));
        } else {
          final idx = int.tryParse(inside);
          if (idx != null) {
            tokens.add((
              recursive: false,
              wildcard: false,
              field: null,
              index: idx,
              slice: null,
            ));
          } else {
            tokens.add((
              recursive: false,
              wildcard: false,
              field: inside,
              index: null,
              slice: null,
            ));
          }
        }
        continue;
      }
      final start = i;
      while (i < expr.length && expr[i] != '.' && expr[i] != '[') {
        i++;
      }
      final name = expr.substring(start, i).trim();
      if (name.isNotEmpty) {
        tokens.add((
          recursive: false,
          wildcard: false,
          field: name,
          index: null,
          slice: null,
        ));
      }
    }
    return tokens;
  }

  static List<String> _jsonValuesToStrings(List<Object?> values) {
    final out = <String>[];
    for (final v in values) {
      if (v == null) continue;
      if (v is List) {
        for (final item in v) {
          if (item != null) out.add(item is String ? item : jsonEncode(item));
        }
      } else if (v is String) {
        out.add(v);
      } else if (v is num || v is bool) {
        out.add(v.toString());
      } else {
        out.add(jsonEncode(v));
      }
    }
    return out;
  }

  // -------------------- Pure-Dart XPath --------------------

  static List<dom.Element> _evalXPathElements(dom.Element? root, String xpath) {
    if (root == null) return const [];
    final steps = _parseXPathSteps(xpath);
    if (steps.isEmpty) return const [];
    var current = <dom.Element>[root];
    for (final step in steps) {
      if (step.axis == 'text' ||
          step.axis == 'attr' ||
          step.axis == 'node' ||
          step.axis == 'string') {
        break;
      }
      current = _stepXPath(current, step);
      if (current.isEmpty) return const [];
    }
    return current;
  }

  static List<String> _evalXPathStrings(dom.Element? root, String xpath) {
    if (root == null) return const [];
    final steps = _parseXPathSteps(xpath);
    if (steps.isEmpty) return const [];

    var current = <dom.Element>[root];
    String? terminalAxis;
    String? terminalAttr;

    for (final step in steps) {
      if (step.axis == 'text' || step.axis == 'node' || step.axis == 'string') {
        terminalAxis = step.axis;
        break;
      }
      if (step.axis == 'attr') {
        terminalAxis = 'attr';
        terminalAttr = step.name;
        break;
      }
      current = _stepXPath(current, step);
      if (current.isEmpty) return const [];
    }

    if (terminalAxis == 'attr' && terminalAttr != null) {
      return _extractFromElements(current, terminalAttr);
    }
    if (terminalAxis == 'node') {
      return _extractFromElements(current, 'html');
    }
    return _extractFromElements(current, 'text');
  }

  static List<dom.Element> _stepXPath(
    List<dom.Element> nodes,
    ({bool descendant, String axis, String name, List<String> predicates}) step,
  ) {
    final result = <dom.Element>[];
    for (final node in nodes) {
      List<dom.Element> candidates;
      if (step.axis == 'self') {
        candidates = [node];
      } else if (step.axis == 'parent') {
        candidates = node.parent == null ? const [] : [node.parent!];
      } else if (step.descendant) {
        candidates = _descendants(node, step.name);
      } else {
        candidates = [
          for (final child in node.children)
            if (step.name == '*' ||
                child.localName?.toLowerCase() == step.name.toLowerCase())
              child,
        ];
      }
      for (final predicate in step.predicates) {
        candidates = _filterXPathPredicate(candidates, predicate);
      }
      result.addAll(candidates);
    }
    return result;
  }

  static List<dom.Element> _descendants(dom.Element root, String tagName) {
    final out = <dom.Element>[];
    final lower = tagName.toLowerCase();
    void walk(dom.Element current) {
      for (final child in current.children) {
        if (lower == '*' || child.localName?.toLowerCase() == lower) {
          out.add(child);
        }
        walk(child);
      }
    }

    walk(root);
    return out;
  }

  static List<dom.Element> _filterXPathPredicate(
    List<dom.Element> candidates,
    String predicate,
  ) {
    if (candidates.isEmpty) return const [];
    final p = predicate.trim();
    if (p.isEmpty) return candidates;

    // Numeric index (1-based)
    final numeric = int.tryParse(p);
    if (numeric != null) {
      final idx = numeric - 1;
      return idx >= 0 && idx < candidates.length ? [candidates[idx]] : const [];
    }
    if (p == 'last()') {
      return [candidates.last];
    }
    final lastMinus = RegExp(r'^last\(\)\s*-\s*(\d+)$').firstMatch(p);
    if (lastMinus != null) {
      final offset = int.parse(lastMinus.group(1)!);
      final idx = candidates.length - 1 - offset;
      return idx >= 0 && idx < candidates.length ? [candidates[idx]] : const [];
    }
    final posMatch = RegExp(r'^position\(\)\s*([<>]=?)\s*(\d+)$').firstMatch(p);
    if (posMatch != null) {
      final op = posMatch.group(1)!;
      final n = int.parse(posMatch.group(2)!);
      return [
        for (var i = 0; i < candidates.length; i++)
          if (_comparePos(i + 1, op, n)) candidates[i],
      ];
    }

    // contains(@attr, 'val') or contains(text(), 'val')
    final containsAttr = RegExp(
      r'''^contains\(\s*@([a-zA-Z0-9_-]+)\s*,\s*['"]([^'"]*)['"]\s*\)$''',
    ).firstMatch(p);
    if (containsAttr != null) {
      final attr = containsAttr.group(1)!;
      final val = containsAttr.group(2)!;
      return candidates
          .where((el) => (el.attributes[attr] ?? '').contains(val))
          .toList();
    }
    final containsText = RegExp(
      r'''^contains\(\s*(?:text\(\)|\.)\s*,\s*['"]([^'"]*)['"]\s*\)$''',
    ).firstMatch(p);
    if (containsText != null) {
      final val = containsText.group(1)!;
      return candidates.where((el) => el.text.contains(val)).toList();
    }

    // @attr='val' or @attr="val"
    final attrEq = RegExp(
      r'''^@([a-zA-Z0-9_-]+)\s*=\s*['"]([^'"]*)['"]$''',
    ).firstMatch(p);
    if (attrEq != null) {
      final attr = attrEq.group(1)!;
      final val = attrEq.group(2)!;
      return candidates.where((el) => el.attributes[attr] == val).toList();
    }

    // @attr presence
    final attrHas = RegExp(r'^@([a-zA-Z0-9_-]+)$').firstMatch(p);
    if (attrHas != null) {
      final attr = attrHas.group(1)!;
      return candidates
          .where((el) => el.attributes.containsKey(attr))
          .toList();
    }

    // text()='val'
    final textEq = RegExp(
      r'''^text\(\)\s*=\s*['"]([^'"]*)['"]$''',
    ).firstMatch(p);
    if (textEq != null) {
      final val = textEq.group(1)!;
      return candidates.where((el) => el.text.trim() == val).toList();
    }

    return candidates;
  }

  static bool _comparePos(int pos, String op, int target) => switch (op) {
    '>' => pos > target,
    '>=' => pos >= target,
    '<' => pos < target,
    '<=' => pos <= target,
    _ => false,
  };

  static List<
    ({bool descendant, String axis, String name, List<String> predicates})
  >
  _parseXPathSteps(String xpath) {
    final steps =
        <
          ({
            bool descendant,
            String axis,
            String name,
            List<String> predicates,
          })
        >[];
    var i = 0;
    while (i < xpath.length) {
      var descendant = false;
      if (xpath.startsWith('//', i)) {
        descendant = true;
        i += 2;
      } else if (xpath[i] == '/') {
        i++;
      }
      if (i >= xpath.length) break;

      final nameStart = i;
      var bracketDepth = 0;
      var parenDepth = 0;
      String? quote;
      while (i < xpath.length) {
        final ch = xpath[i];
        if (quote != null) {
          if (ch == quote) quote = null;
        } else if (ch == '\'' || ch == '"') {
          quote = ch;
        } else if (ch == '[') {
          bracketDepth++;
        } else if (ch == ']' && bracketDepth > 0) {
          bracketDepth--;
        } else if (ch == '(') {
          parenDepth++;
        } else if (ch == ')' && parenDepth > 0) {
          parenDepth--;
        } else if (ch == '/' && bracketDepth == 0 && parenDepth == 0) {
          break;
        }
        i++;
      }
      final rawStep = xpath.substring(nameStart, i).trim();
      if (rawStep.isEmpty) continue;

      final predicates = <String>[];
      var base = rawStep;
      final predStart = rawStep.indexOf('[');
      if (predStart >= 0) {
        base = rawStep.substring(0, predStart).trim();
        var cursor = predStart;
        while (cursor < rawStep.length) {
          if (rawStep[cursor] != '[') {
            cursor++;
            continue;
          }
          var depth = 0;
          String? q;
          var end = cursor;
          while (end < rawStep.length) {
            final c = rawStep[end];
            if (q != null) {
              if (c == q) q = null;
            } else if (c == '\'' || c == '"') {
              q = c;
            } else if (c == '[') {
              depth++;
            } else if (c == ']') {
              depth--;
              if (depth == 0) break;
            }
            end++;
          }
          if (end < rawStep.length) {
            predicates.add(rawStep.substring(cursor + 1, end).trim());
            cursor = end + 1;
          } else {
            break;
          }
        }
      }

      if (base == '.') {
        steps.add((
          descendant: false,
          axis: 'self',
          name: '.',
          predicates: predicates,
        ));
      } else if (base == '..') {
        steps.add((
          descendant: false,
          axis: 'parent',
          name: '..',
          predicates: predicates,
        ));
      } else if (base == 'text()') {
        steps.add((
          descendant: descendant,
          axis: 'text',
          name: 'text()',
          predicates: predicates,
        ));
      } else if (base == 'node()') {
        steps.add((
          descendant: descendant,
          axis: 'node',
          name: 'node()',
          predicates: predicates,
        ));
      } else if (base == 'string()') {
        steps.add((
          descendant: descendant,
          axis: 'string',
          name: 'string()',
          predicates: predicates,
        ));
      } else if (base.startsWith('@')) {
        steps.add((
          descendant: descendant,
          axis: 'attr',
          name: base.substring(1),
          predicates: predicates,
        ));
      } else {
        steps.add((
          descendant: descendant,
          axis: 'child',
          name: base.isEmpty ? '*' : base,
          predicates: predicates,
        ));
      }
    }
    return steps;
  }

  // -------------------- Chapter HTML Formatting --------------------

  static String formatChapterContent(
    String raw, {
    required String baseUrl,
    String? replaceRegex,
  }) {
    if (raw.trim().isEmpty) return '';

    var text = raw;
    // Strip script, style, noscript blocks.
    text = text.replaceAll(
      RegExp(
        r'<(script|style|noscript)\b[^>]*>[\s\S]*?</\1>',
        caseSensitive: false,
      ),
      '',
    );

    // Preserve <img> elements as Wenku8_Flutter illustration markers.
    text = text.replaceAllMapped(
      RegExp(r'<img\b[^>]*>', caseSensitive: false),
      (match) {
        final tag = match.group(0) ?? '';
        final srcMatch = RegExp(
          r'''(?:data-original|data-src|data-lazy-src|src)\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))''',
          caseSensitive: false,
        ).firstMatch(tag);
        final rawSrc =
            srcMatch?.group(1) ?? srcMatch?.group(2) ?? srcMatch?.group(3);
        if (rawSrc == null || rawSrc.trim().isEmpty) return '';
        final resolved = BookSourceHttp.resolveUrl(baseUrl, rawSrc);
        if (resolved.isEmpty) return '';
        final clean = ParsedLegadoUrl.parse(resolved).url;
        if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
          return '';
        }
        return '\n\n<!--image-->$clean<!--image-->\n\n';
      },
    );

    // Replace line breaks and block boundaries with newlines.
    text = text.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );
    text = text.replaceAll(
      RegExp(
        r'</(?:p|div|li|tr|h[1-6]|blockquote|section|article)\s*>',
        caseSensitive: false,
      ),
      '\n',
    );
    text = text.replaceAll(
      RegExp(
        r'<(?:p|div|li|tr|h[1-6]|blockquote|section|article)\b[^>]*>',
        caseSensitive: false,
      ),
      '\n',
    );

    // Strip only real HTML tags so plain text containing `<...>` stays intact.
    text = text.replaceAll(RegExp(r'</?[a-zA-Z][a-zA-Z0-9-]*(?:\s[^>]*)?/?>'), '');
    text = decodeHtmlEntities(text);

    // Apply optional replaceRegex from ruleContent.
    if (replaceRegex != null && replaceRegex.trim().isNotEmpty) {
      final spec = replaceRegex.trim();
      if (spec.startsWith('##')) {
        text = _applyRegexSpec(text, spec);
      } else {
        try {
          text = text.replaceAll(RegExp(spec, dotAll: true), '');
        } on FormatException {
          // Ignore malformed user regex.
        }
      }
    }

    // Normalize paragraphs.
    final lines = <String>[];
    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final cleaned = rawLine
          .replaceAll('\u00A0', ' ')
          .replaceAll(RegExp(r'^[\s\u3000]+|[\s\u3000]+$'), '');
      if (cleaned.isNotEmpty) {
        lines.add(cleaned);
      }
    }
    return lines.join('\n\n');
  }

  static String decodeHtmlEntities(String input) {
    if (!input.contains('&')) return input;
    var out = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ensp;', ' ')
        .replaceAll('&emsp;', '　')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', '\'')
        .replaceAll('&#39;', '\'')
        .replaceAll('&mdash;', '—')
        .replaceAll('&hellip;', '…')
        .replaceAll('&middot;', '·')
        .replaceAll('&amp;', '&');
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null && code > 0 && code <= 0x10FFFF
          ? String.fromCharCode(code)
          : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null && code > 0 && code <= 0x10FFFF
          ? String.fromCharCode(code)
          : m.group(0)!;
    });
    return out;
  }

  // -------------------- Async Legado JS + Rule Execution --------------------

  static bool containsJs(String? rule) {
    if (rule == null || rule.isEmpty) return false;
    final lower = rule.toLowerCase();
    return lower.contains('<js>') || lower.contains('@js:');
  }

  static bool _isTemplatePlaceholder(String inner) => const {
    'key',
    'page',
    'page-1',
    'page+1',
    'searchKey',
    'searchPage',
  }.contains(inner.trim());

  static bool _looksLikeJsExpr(String expr, {LegadoBookSource? source}) {
    final t = expr.trim();
    if (t.isEmpty) return false;
    if (t.startsWith(r'$.') ||
        t.startsWith(r'$[') ||
        t.startsWith('@') ||
        t.startsWith('/') ||
        t.startsWith('class.') ||
        t.startsWith('id.') ||
        t.startsWith('tag.') ||
        t.startsWith('text.')) {
      return false;
    }
    if (t.contains('java.') ||
        t.contains('source.') ||
        t.contains('cookie.') ||
        t.contains('cache.') ||
        t.contains('book.') ||
        t.contains('chapter.') ||
        t.contains('result.') ||
        t.contains('(') ||
        t.contains(')') ||
        t.contains(';') ||
        t.contains('=>') ||
        t.contains('?') ||
        t.contains('String(') ||
        t.contains('parseInt(') ||
        t.contains('encodeURIComponent(')) {
      return true;
    }
    return source?.jsLib?.trim().isNotEmpty == true && !t.contains('@');
  }

  static List<({bool isJs, String code})> _splitJsSteps(String rule) {
    final steps = <({bool isJs, String code})>[];
    final tagRegex = RegExp(r'<js>([\s\S]*?)</js>', caseSensitive: false);
    var cursor = 0;

    void addNonTagChunk(String chunk) {
      final trimmed = chunk.trim();
      if (trimmed.isEmpty) return;
      final atJsIdx = _findAtJsIndex(trimmed);
      if (atJsIdx < 0) {
        steps.add((isJs: false, code: trimmed));
      } else {
        final before = trimmed.substring(0, atJsIdx).trim();
        final jsBody = trimmed.substring(atJsIdx + 4).trim();
        if (before.isNotEmpty) steps.add((isJs: false, code: before));
        if (jsBody.isNotEmpty) steps.add((isJs: true, code: jsBody));
      }
    }

    for (final match in tagRegex.allMatches(rule)) {
      if (match.start > cursor) {
        addNonTagChunk(rule.substring(cursor, match.start));
      }
      final jsCode = match.group(1)?.trim() ?? '';
      if (jsCode.isNotEmpty) steps.add((isJs: true, code: jsCode));
      cursor = match.end;
    }
    if (cursor < rule.length) {
      addNonTagChunk(rule.substring(cursor));
    }
    return steps;
  }

  static int _findAtJsIndex(String input) {
    final lower = input.toLowerCase();
    var bracketDepth = 0;
    var parenDepth = 0;
    String? quote;
    for (var i = 0; i <= input.length - 4; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote && (i == 0 || input[i - 1] != '\\')) quote = null;
        continue;
      }
      if (ch == '\'' || ch == '"') {
        quote = ch;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (ch == '(') {
        parenDepth++;
      } else if (ch == ')' && parenDepth > 0) {
        parenDepth--;
      } else if (bracketDepth == 0 &&
          parenDepth == 0 &&
          lower.startsWith('@js:', i)) {
        return i;
      }
    }
    return -1;
  }

  static Future<Map<String, String>> _collectCookiesForJs(
    LegadoBookSource? source,
    BookSourceCookieJar? cookieJar,
  ) async {
    if (cookieJar == null || source == null) return const {};
    await cookieJar.load();
    final map = <String, String>{};
    final c1 = cookieJar.cookieStringForUrl(source.bookSourceUrl);
    if (c1.isNotEmpty) map[source.bookSourceUrl] = c1;
    final loginUrl = source.loginUrl?.trim();
    if (loginUrl != null && loginUrl.isNotEmpty) {
      final c2 = cookieJar.cookieStringForUrl(loginUrl);
      if (c2.isNotEmpty) map[loginUrl] = c2;
    }
    return map;
  }

  static Future<void> _syncJsSideEffects(
    LegadoJsResult res,
    Map<String, String> vars,
    BookSourceCookieJar? cookieJar,
  ) async {
    if (res.vars.isNotEmpty) vars.addAll(res.vars);
    if (cookieJar != null && res.cookieUpdates.isNotEmpty) {
      for (final entry in res.cookieUpdates.entries) {
        await cookieJar.saveCookieHeader(
          entry.key,
          entry.value,
          replaceCookies: true,
        );
      }
    }
  }

  static Future<Map<String, String>> evalHeaderAsync(
    LegadoBookSource source, {
    BookSourceCookieJar? cookieJar,
  }) async {
    final raw = source.header?.trim();
    if (raw == null || raw.isEmpty) return const {};
    if (!containsJs(raw) && !raw.contains('{{')) {
      return source.parsedHeaders;
    }
    final ctx = LegadoRuleContext(
      rawBody: '',
      baseUrl: source.bookSourceUrl,
      source: source,
    );
    final evaluated = await evalUrlAsync(
      raw,
      source: source,
      vars: ctx.vars,
      cookieJar: cookieJar,
    );
    return source.copyWith(header: evaluated).parsedHeaders;
  }

  static Future<String> evalUrlAsync(
    String rawUrl, {
    required LegadoBookSource source,
    String? key,
    int page = 1,
    Map<String, String>? vars,
    BookSourceCookieJar? cookieJar,
    LegadoRuleContext? itemCtx,
  }) async {
    var current = rawUrl.trim();
    if (current.isEmpty) return '';

    final workingVars = vars ?? itemCtx?.vars ?? <String, String>{};
    final cookies = await _collectCookiesForJs(source, cookieJar);

    if (containsJs(current)) {
      final steps = _splitJsSteps(current);
      Object? acc = itemCtx != null ? itemCtx.toJsInput() : '';
      for (final step in steps) {
        if (!step.isJs) {
          if (itemCtx != null) {
            final res = await selectStringAsync(
              itemCtx,
              step.code,
              source: source,
              cookieJar: cookieJar,
            );
            acc = res;
          } else {
            acc = step.code;
          }
          continue;
        }
        final jsRes = await LocalPlatform.evalLegadoJs(
          script: step.code,
          jsLib: source.jsLib ?? '',
          result: acc,
          resultIsHtml: itemCtx?.isHtml ?? false,
          baseUrl: itemCtx?.baseUrl ?? source.bookSourceUrl,
          key: key,
          page: page,
          source: source.toJsMap(),
          book: itemCtx?.bookInfo,
          chapter: itemCtx?.chapterInfo,
          vars: workingVars,
          cookies: cookies,
        );
        if (jsRes == null) return '';
        await _syncJsSideEffects(jsRes, workingVars, cookieJar);
        acc = jsRes.value;
      }
      current = acc == null
          ? ''
          : (acc is Map || acc is List ? jsonEncode(acc) : acc.toString().trim());
    }

    if (current.contains('{{') && current.contains('}}')) {
      final matches = RegExp(r'\{\{([\s\S]*?)\}\}').allMatches(current).toList();
      if (matches.isNotEmpty) {
        final buf = StringBuffer();
        var cursor = 0;
        for (final match in matches) {
          buf.write(current.substring(cursor, match.start));
          final rawInner = match.group(1) ?? '';
          final inner = rawInner.trim();
          if (_isTemplatePlaceholder(inner)) {
            buf.write(match.group(0));
          } else if (itemCtx != null && !_looksLikeJsExpr(inner, source: source)) {
            final val = await selectStringAsync(
              itemCtx,
              inner,
              source: source,
              cookieJar: cookieJar,
            );
            buf.write(val);
          } else if (_looksLikeJsExpr(inner, source: source)) {
            final jsRes = await LocalPlatform.evalLegadoJs(
              script: inner,
              jsLib: source.jsLib ?? '',
              result: itemCtx?.toJsInput() ?? '',
              resultIsHtml: itemCtx?.isHtml ?? false,
              baseUrl: itemCtx?.baseUrl ?? source.bookSourceUrl,
              key: key,
              page: page,
              source: source.toJsMap(),
              book: itemCtx?.bookInfo,
              chapter: itemCtx?.chapterInfo,
              vars: workingVars,
              cookies: cookies,
            );
            if (jsRes != null) {
              await _syncJsSideEffects(jsRes, workingVars, cookieJar);
              if (jsRes.value != null) buf.write(jsRes.value.toString());
            }
          } else {
            buf.write(match.group(0));
          }
          cursor = match.end;
        }
        buf.write(current.substring(cursor));
        current = buf.toString();
      }
    }

    return current.trim();
  }

  static Future<List<LegadoRuleContext>> selectElementsAsync(
    LegadoRuleContext ctx,
    String? rawRule, {
    LegadoBookSource? source,
    BookSourceCookieJar? cookieJar,
  }) async {
    if (rawRule == null) return const [];
    final trimmed = rawRule.trim();
    if (trimmed.isEmpty) return const [];

    final effectiveSource = source ?? ctx.source;
    if (!containsJs(trimmed) && !trimmed.contains('{{')) {
      return selectElements(ctx, trimmed);
    }

    var working = trimmed;
    var reverse = false;
    if (working.startsWith('-') && !working.startsWith('--')) {
      reverse = true;
      working = working.substring(1).trim();
    }

    if (!containsJs(working)) {
      final list = selectElements(ctx, working);
      return reverse && list.length > 1 ? list.reversed.toList() : list;
    }

    final steps = _splitJsSteps(working);
    var currentItems = <LegadoRuleContext>[ctx];
    final cookies = await _collectCookiesForJs(effectiveSource, cookieJar);

    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      if (!step.isJs) {
        final next = <LegadoRuleContext>[];
        for (final item in currentItems) {
          next.addAll(selectElements(item, step.code));
        }
        currentItems = next;
        if (currentItems.isEmpty) return const [];
      } else {
        final target = currentItems.first;
        final jsInput = currentItems.length == 1
            ? target.toJsInput()
            : [for (final item in currentItems) item.toJsInput()];
        final jsRes = await LocalPlatform.evalLegadoJs(
          script: step.code,
          jsLib: effectiveSource?.jsLib ?? '',
          result: jsInput,
          resultIsHtml: target.isHtml,
          baseUrl: target.baseUrl,
          source: effectiveSource?.toJsMap(),
          book: target.bookInfo,
          chapter: target.chapterInfo,
          vars: target.vars,
          cookies: cookies,
        );
        if (jsRes == null) return const [];
        await _syncJsSideEffects(jsRes, target.vars, cookieJar);
        final val = jsRes.value;
        if (val == null) {
          currentItems = const [];
        } else if (val is List) {
          currentItems = [for (final el in val) target.withRaw(el)];
        } else {
          currentItems = [target.withRaw(val)];
        }
        if (currentItems.isEmpty) return const [];
      }
    }

    return reverse && currentItems.length > 1
        ? currentItems.reversed.toList()
        : currentItems;
  }

  static Future<String> selectStringAsync(
    LegadoRuleContext ctx,
    String? rawRule, {
    bool isUrl = false,
    LegadoBookSource? source,
    BookSourceCookieJar? cookieJar,
    String? title,
  }) async {
    final values = await selectStringsAsync(
      ctx,
      rawRule,
      isUrl: isUrl,
      source: source,
      cookieJar: cookieJar,
      title: title,
    );
    if (values.isEmpty) return '';
    if (isUrl) return values.first;
    return values.join('\n').trim();
  }

  static Future<List<String>> selectStringsAsync(
    LegadoRuleContext ctx,
    String? rawRule, {
    bool isUrl = false,
    LegadoBookSource? source,
    BookSourceCookieJar? cookieJar,
    String? title,
  }) async {
    if (rawRule == null) return const [];
    final trimmed = rawRule.trim();
    if (trimmed.isEmpty) return const [];

    final effectiveSource = source ?? ctx.source;
    if (!containsJs(trimmed) && !trimmed.contains('{{')) {
      return selectStrings(ctx, trimmed, isUrl: isUrl);
    }

    final rule = _processPutAndGet(ctx, trimmed);
    if (rule.isEmpty) return const [];

    // Fast pure-template path when there is no <js>/@js: outside {{...}}
    if (!containsJs(rule)) {
      final (expr, regexSpec) = _splitRegexPart(rule);
      final interpolated = await _evaluateTemplateAsync(
        ctx,
        expr,
        source: effectiveSource,
        cookieJar: cookieJar,
        title: title,
      );
      var clean = _applyRegexSpec(interpolated, regexSpec).trim();
      if (clean.isEmpty) return const [];
      if (isUrl) {
        clean = BookSourceHttp.resolveUrl(ctx.baseUrl, clean);
        if (clean.isEmpty) return const [];
      }
      return [clean];
    }

    // Sequential mixed rule / JS evaluation
    final steps = _splitJsSteps(rule);
    final cookies = await _collectCookiesForJs(effectiveSource, cookieJar);
    Object? currentVal = ctx.toJsInput();
    var currentIsHtml = ctx.isHtml;
    LegadoRuleContext stepCtx = ctx;

    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      if (!step.isJs) {
        if (i > 0 && step.code.trimLeft().startsWith('##')) {
          currentVal = _applyRegexSpec(
            currentVal?.toString() ?? '',
            step.code.trimLeft(),
          );
          currentIsHtml = false;
        } else if (i == 0) {
          final strs = await selectStringsAsync(
            stepCtx,
            step.code,
            source: effectiveSource,
            cookieJar: cookieJar,
            title: title,
          );
          currentVal = strs.length == 1
              ? strs.first
              : (strs.isEmpty ? '' : strs.join('\n'));
          currentIsHtml = false;
        } else {
          final (expr, regexSpec) = _splitRegexPart(step.code);
          final evaluated = selectStrings(stepCtx, expr);
          final joined = evaluated.join('\n');
          final applied = _applyRegexSpec(joined, regexSpec);
          currentVal = applied;
          currentIsHtml = false;
        }
        stepCtx = ctx.withRaw(currentVal);
      } else {
        final jsRes = await LocalPlatform.evalLegadoJs(
          script: step.code,
          jsLib: effectiveSource?.jsLib ?? '',
          result: currentVal,
          resultIsHtml: currentIsHtml,
          baseUrl: ctx.baseUrl,
          title: title,
          source: effectiveSource?.toJsMap(),
          book: ctx.bookInfo,
          chapter: ctx.chapterInfo,
          vars: ctx.vars,
          cookies: cookies,
        );
        if (jsRes == null) return const [];
        await _syncJsSideEffects(jsRes, ctx.vars, cookieJar);
        currentVal = jsRes.value;
        currentIsHtml = false;
        if (currentVal != null) {
          stepCtx = ctx.withRaw(currentVal);
        }
      }
    }

    if (currentVal == null) return const [];
    final outList = currentVal is List
        ? [for (final v in currentVal) if (v != null) v.toString().trim()]
        : [currentVal.toString().trim()];

    final processed = <String>[];
    for (var item in outList) {
      if (item.isEmpty) continue;
      if (isUrl) {
        item = BookSourceHttp.resolveUrl(ctx.baseUrl, item);
        if (item.isEmpty) continue;
      }
      processed.add(item);
    }
    return processed;
  }

  static Future<String> _evaluateTemplateAsync(
    LegadoRuleContext ctx,
    String template, {
    LegadoBookSource? source,
    BookSourceCookieJar? cookieJar,
    String? title,
  }) async {
    final matches = RegExp(r'\{\{([\s\S]*?)\}\}').allMatches(template).toList();
    if (matches.isEmpty) return template;
    final cookies = await _collectCookiesForJs(source, cookieJar);
    final buf = StringBuffer();
    var cursor = 0;
    for (final match in matches) {
      buf.write(template.substring(cursor, match.start));
      final inner = match.group(1)?.trim() ?? '';
      if (inner.isNotEmpty) {
        if (_looksLikeJsExpr(inner, source: source)) {
          final jsRes = await LocalPlatform.evalLegadoJs(
            script: inner,
            jsLib: source?.jsLib ?? '',
            result: ctx.toJsInput(),
            resultIsHtml: ctx.isHtml,
            baseUrl: ctx.baseUrl,
            title: title,
            source: source?.toJsMap(),
            book: ctx.bookInfo,
            chapter: ctx.chapterInfo,
            vars: ctx.vars,
            cookies: cookies,
          );
          if (jsRes != null) {
            await _syncJsSideEffects(jsRes, ctx.vars, cookieJar);
            if (jsRes.value != null) buf.write(jsRes.value.toString());
          }
        } else {
          final val = await selectStringAsync(
            ctx,
            inner,
            source: source,
            cookieJar: cookieJar,
            title: title,
          );
          buf.write(val);
        }
      }
      cursor = match.end;
    }
    buf.write(template.substring(cursor));
    return buf.toString();
  }
}
