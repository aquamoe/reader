import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'book_source_http.dart';
import 'book_source_model.dart';

class BookSourceStore extends ChangeNotifier {
  BookSourceStore(this.file);

  final File file;
  final Map<String, LegadoBookSource> _sources = {};
  Future<void> _writes = Future.value();
  Future<void>? _loading;
  bool _loaded = false;
  bool _disposed = false;

  bool get loaded => _loaded;

  static Future<BookSourceStore> forApp() async {
    final support = await getApplicationSupportDirectory();
    return BookSourceStore(
      File('${support.path}/custom-book-sources-v1.json'),
    );
  }

  List<LegadoBookSource> get sources {
    final list = _sources.values.toList();
    list.sort((a, b) {
      final order = a.customOrder.compareTo(b.customOrder);
      return order != 0
          ? order
          : a.bookSourceName.compareTo(b.bookSourceName);
    });
    return List.unmodifiable(list);
  }

  List<LegadoBookSource> get enabledSources =>
      List.unmodifiable(sources.where((s) => s.enabled));

  List<String> get groups {
    final set = <String>{};
    for (final source in _sources.values) {
      final raw = source.bookSourceGroup;
      if (raw == null || raw.trim().isEmpty) continue;
      for (final part in raw.split(RegExp(r'[,，;；]+'))) {
        final clean = part.trim();
        if (clean.isNotEmpty) set.add(clean);
      }
    }
    final list = set.toList()..sort();
    return List.unmodifiable(list);
  }

  LegadoBookSource? byUrl(String url) => _sources[normalizeSourceKey(url)];

  static String normalizeSourceKey(String url) {
    var s = url.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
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
      final length = await file.length();
      if (length == 0 || length > 8 * 1024 * 1024) {
        _loaded = true;
        return;
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['sources'] is List) {
        _sources.clear();
        for (final entry in decoded['sources'] as List) {
          if (entry is! Map) continue;
          try {
            final src = LegadoBookSource.fromJson({
              for (final e in entry.entries) e.key.toString(): e.value,
            });
            _sources[normalizeSourceKey(src.bookSourceUrl)] = src;
          } on FormatException {
            // Skip corrupted entry.
          }
        }
      }
    } on FileSystemException {
      // Keep empty state on read failure.
    } on FormatException {
      // Keep empty state on JSON corruption.
    }
    _loaded = true;
    _changed();
  }

  Future<({int added, int updated, int skipped})> importJson(
    String rawJson,
  ) async {
    await load();
    final parsed = LegadoBookSource.parseList(rawJson);
    var added = 0;
    var updated = 0;
    var skipped = 0;
    final seen = <String>{};
    for (final source in parsed) {
      final key = normalizeSourceKey(source.bookSourceUrl);
      if (key.isEmpty || !seen.add(key)) {
        skipped++;
        continue;
      }
      if (_sources.containsKey(key)) {
        updated++;
      } else {
        added++;
      }
      _sources[key] = source;
    }
    await _persist();
    _changed();
    return (added: added, updated: updated, skipped: skipped);
  }

  Future<({int added, int updated, int skipped})> importFromUrl(
    String url, {
    BookSourceHttp? http,
  }) async {
    var target = url.trim();
    final unwrapped = unwrapLegadoImportUrl(target);
    if (unwrapped != null) {
      target = unwrapped.url;
    }
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      throw const FormatException('请输入以 http:// 或 https:// 开头的书源链接');
    }
    final client = http ?? BookSourceHttp();
    final response = await client.request(target, baseUrl: target);
    return importJson(response.body);
  }

  Future<void> setEnabled(String sourceUrl, bool enabled) async {
    await load();
    final key = normalizeSourceKey(sourceUrl);
    final existing = _sources[key];
    if (existing == null || existing.enabled == enabled) return;
    _sources[key] = existing.copyWith(enabled: enabled);
    await _persist();
    _changed();
  }

  Future<void> setManyEnabled(Iterable<String> sourceUrls, bool enabled) async {
    await load();
    var changed = false;
    for (final url in sourceUrls) {
      final key = normalizeSourceKey(url);
      final existing = _sources[key];
      if (existing != null && existing.enabled != enabled) {
        _sources[key] = existing.copyWith(enabled: enabled);
        changed = true;
      }
    }
    if (!changed) return;
    await _persist();
    _changed();
  }

  Future<void> setAllEnabled(bool enabled) async {
    await load();
    var changed = false;
    for (final entry in _sources.entries.toList()) {
      if (entry.value.enabled != enabled) {
        _sources[entry.key] = entry.value.copyWith(enabled: enabled);
        changed = true;
      }
    }
    if (!changed) return;
    await _persist();
    _changed();
  }

  Future<void> remove(String sourceUrl) async {
    await load();
    final key = normalizeSourceKey(sourceUrl);
    if (_sources.remove(key) == null) return;
    await _persist();
    _changed();
  }

  Future<int> removeMany(Iterable<String> sourceUrls) async {
    await load();
    var removed = 0;
    for (final url in sourceUrls) {
      final key = normalizeSourceKey(url);
      if (_sources.remove(key) != null) {
        removed++;
      }
    }
    if (removed == 0) return 0;
    await _persist();
    _changed();
    return removed;
  }

  Future<void> clearAll() async {
    await load();
    if (_sources.isEmpty) return;
    _sources.clear();
    await _persist();
    _changed();
  }

  String exportJson({bool pretty = true}) {
    final list = [for (final s in sources) s.toJson()];
    return pretty
        ? const JsonEncoder.withIndent('  ').convert(list)
        : jsonEncode(list);
  }

  String exportSelectedJson(Iterable<String> sourceUrls, {bool pretty = true}) {
    final keys = {for (final u in sourceUrls) normalizeSourceKey(u)};
    final list = [
      for (final s in sources)
        if (keys.contains(normalizeSourceKey(s.bookSourceUrl))) s.toJson(),
    ];
    return pretty
        ? const JsonEncoder.withIndent('  ').convert(list)
        : jsonEncode(list);
  }

  Future<void> _persist() {
    final payload = jsonEncode({
      'version': 1,
      'sources': [for (final s in sources) s.toJson()],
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
