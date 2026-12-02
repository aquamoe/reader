import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../book_identity.dart';
import '../catalog.dart';

class CustomBookChapterRecord {
  const CustomBookChapterRecord({
    required this.id,
    required this.title,
    required this.url,
    this.volumeId = 0,
    this.volumeTitle = '',
  });

  final int id;
  final String title;
  final String url;
  final int volumeId;
  final String volumeTitle;

  NovelChapter toNovelChapter() => NovelChapter(
    title,
    '',
    id: id,
    volumeId: volumeId,
    volumeTitle: volumeTitle,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    if (volumeId != 0) 'volumeId': volumeId,
    if (volumeTitle.isNotEmpty) 'volumeTitle': volumeTitle,
  };

  factory CustomBookChapterRecord.fromJson(Map<String, dynamic> json) =>
      CustomBookChapterRecord(
        id: json['id'] is int ? json['id'] as int : 0,
        title: json['title'] is String ? json['title'] as String : '',
        url: json['url'] is String ? json['url'] as String : '',
        volumeId: json['volumeId'] is int ? json['volumeId'] as int : 0,
        volumeTitle: json['volumeTitle'] is String
            ? json['volumeTitle'] as String
            : '',
      );
}

class CustomBookRecord {
  const CustomBookRecord({
    required this.id,
    required this.sourceUrl,
    required this.sourceName,
    required this.bookUrl,
    required this.title,
    this.author = '',
    this.genre = '',
    this.summary = '',
    this.coverUrl,
    this.tocUrl,
    this.lastUpdate,
    this.isComplete = false,
    this.chapters = const [],
    this.nextChapterId = 1,
  });

  final int id;
  final String sourceUrl;
  final String sourceName;
  final String bookUrl;
  final String title;
  final String author;
  final String genre;
  final String summary;
  final String? coverUrl;
  final String? tocUrl;
  final String? lastUpdate;
  final bool isComplete;
  final List<CustomBookChapterRecord> chapters;
  final int nextChapterId;

  CustomBookRecord copyWith({
    String? sourceName,
    String? title,
    String? author,
    String? genre,
    String? summary,
    String? coverUrl,
    String? tocUrl,
    String? lastUpdate,
    bool? isComplete,
    List<CustomBookChapterRecord>? chapters,
    int? nextChapterId,
  }) => CustomBookRecord(
    id: id,
    sourceUrl: sourceUrl,
    sourceName: sourceName ?? this.sourceName,
    bookUrl: bookUrl,
    title: title ?? this.title,
    author: author ?? this.author,
    genre: genre ?? this.genre,
    summary: summary ?? this.summary,
    coverUrl: coverUrl ?? this.coverUrl,
    tocUrl: tocUrl ?? this.tocUrl,
    lastUpdate: lastUpdate ?? this.lastUpdate,
    isComplete: isComplete ?? this.isComplete,
    chapters: chapters ?? this.chapters,
    nextChapterId: nextChapterId ?? this.nextChapterId,
  );

  Novel toNovel() => Novel(
    id: id,
    title: title,
    author: author.isEmpty ? '未知作者' : author,
    genre: genre,
    summary: summary,
    colors: _paletteFor('$sourceUrl\n$bookUrl'),
    chapters: [for (final c in chapters) c.toNovelChapter()],
    isComplete: isComplete,
    coverUrl: coverUrl,
    lastUpdate: lastUpdate,
    chapterCount: chapters.length,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'sourceUrl': sourceUrl,
    'sourceName': sourceName,
    'bookUrl': bookUrl,
    'title': title,
    'author': author,
    'genre': genre,
    'summary': summary,
    if (coverUrl != null && coverUrl!.isNotEmpty) 'coverUrl': coverUrl,
    if (tocUrl != null && tocUrl!.isNotEmpty) 'tocUrl': tocUrl,
    if (lastUpdate != null && lastUpdate!.isNotEmpty) 'lastUpdate': lastUpdate,
    'isComplete': isComplete,
    'nextChapterId': nextChapterId,
    'chapters': [for (final c in chapters) c.toJson()],
  };

  factory CustomBookRecord.fromJson(Map<String, dynamic> json) {
    final chaptersRaw = json['chapters'];
    final chapters = <CustomBookChapterRecord>[];
    if (chaptersRaw is List) {
      for (final item in chaptersRaw) {
        if (item is Map) {
          final parsed = CustomBookChapterRecord.fromJson({
            for (final e in item.entries) e.key.toString(): e.value,
          });
          if (parsed.id > 0 && parsed.url.isNotEmpty) {
            chapters.add(parsed);
          }
        }
      }
    }
    return CustomBookRecord(
      id: json['id'] is int ? json['id'] as int : 0,
      sourceUrl: json['sourceUrl'] is String ? json['sourceUrl'] as String : '',
      sourceName: json['sourceName'] is String
          ? json['sourceName'] as String
          : '',
      bookUrl: json['bookUrl'] is String ? json['bookUrl'] as String : '',
      title: json['title'] is String ? json['title'] as String : '',
      author: json['author'] is String ? json['author'] as String : '',
      genre: json['genre'] is String ? json['genre'] as String : '',
      summary: json['summary'] is String ? json['summary'] as String : '',
      coverUrl: json['coverUrl'] is String ? json['coverUrl'] : null,
      tocUrl: json['tocUrl'] is String ? json['tocUrl'] : null,
      lastUpdate: json['lastUpdate'] is String ? json['lastUpdate'] : null,
      isComplete: json['isComplete'] == true,
      nextChapterId: json['nextChapterId'] is int
          ? (json['nextChapterId'] as int).clamp(1, 1 << 30)
          : (chapters.length + 1),
      chapters: chapters,
    );
  }

  static const _palettes = <(Color, Color)>[
    (Color(0xFF5E87B8), Color(0xFF222C5B)),
    (Color(0xFF66C9BC), Color(0xFF276A8F)),
    (Color(0xFFE6A5B7), Color(0xFF8F658E)),
    (Color(0xFFE9B277), Color(0xFFB76E6E)),
    (Color(0xFF7CA982), Color(0xFF243E36)),
    (Color(0xFFD08C60), Color(0xFF6B4226)),
    (Color(0xFF8E9AAF), Color(0xFF3D405B)),
    (Color(0xFFB5838D), Color(0xFF6D6875)),
  ];

  static List<Color> _paletteFor(String key) {
    final digest = sha256.convert(utf8.encode(key)).bytes;
    final pair = _palettes[digest[0] % _palettes.length];
    return [pair.$1, pair.$2];
  }
}

class CustomBookRegistry extends ChangeNotifier {
  CustomBookRegistry(this.file);

  final File file;
  final Map<int, CustomBookRecord> _byId = {};
  final Map<String, int> _byUrlKey = {};
  Future<void> _writes = Future.value();
  Future<void>? _loading;
  bool _loaded = false;
  bool _disposed = false;

  static Future<CustomBookRegistry> forApp() async {
    final support = await getApplicationSupportDirectory();
    return CustomBookRegistry(
      File('${support.path}/custom-books-registry-v1.json'),
    );
  }

  List<Novel> get allNovels =>
      List.unmodifiable([for (final r in _byId.values) r.toNovel()]);

  CustomBookRecord? byId(int id) => _byId[id];

  Novel? toNovel(int id) => _byId[id]?.toNovel();

  String? sourceNameOf(int id) {
    final name = _byId[id]?.sourceName.trim();
    return name == null || name.isEmpty ? null : name;
  }

  String? sourceUrlOf(int id) => _byId[id]?.sourceUrl;

  String? chapterUrlOf(int novelId, int chapterId) {
    final record = _byId[novelId];
    if (record == null) return null;
    for (final c in record.chapters) {
      if (c.id == chapterId) return c.url;
    }
    return null;
  }

  static String _urlKey(String sourceUrl, String bookUrl) =>
      '${sourceUrl.trim()}\n${bookUrl.trim()}';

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
      if (length == 0 || length > 16 * 1024 * 1024) {
        _loaded = true;
        return;
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['books'] is List) {
        _byId.clear();
        _byUrlKey.clear();
        for (final entry in decoded['books'] as List) {
          if (entry is! Map) continue;
          final record = CustomBookRecord.fromJson({
            for (final e in entry.entries) e.key.toString(): e.value,
          });
          if (!isCustomSourceBook(record.id) ||
              record.sourceUrl.isEmpty ||
              record.bookUrl.isEmpty) {
            continue;
          }
          _byId[record.id] = record;
          _byUrlKey[_urlKey(record.sourceUrl, record.bookUrl)] = record.id;
        }
      }
    } on FileSystemException {
      // Ignore read errors and keep empty registry.
    } on FormatException {
      // Ignore corrupt registry file.
    }
    _loaded = true;
    _changed();
  }

  int _allocateId(String key) {
    final existing = _byUrlKey[key];
    if (existing != null) return existing;
    final digest = sha256.convert(utf8.encode(key)).bytes;
    final rawOffset =
        ((digest[0] << 24) |
            (digest[1] << 16) |
            (digest[2] << 8) |
            digest[3]) &
        0x1fffffff;
    var candidate = customSourceBookIdStart + rawOffset;
    var attempts = 0;
    while (_byId.containsKey(candidate) && attempts < 1024) {
      final nextOffset = (candidate - customSourceBookIdStart + 1) & 0x1fffffff;
      candidate = customSourceBookIdStart + nextOffset;
      attempts++;
    }
    return candidate;
  }

  Future<Novel> registerOrUpdate({
    required String sourceUrl,
    required String sourceName,
    required String bookUrl,
    required String title,
    String author = '',
    String genre = '',
    String summary = '',
    String? coverUrl,
    String? tocUrl,
    String? lastUpdate,
    bool isComplete = false,
  }) async {
    await load();
    final key = _urlKey(sourceUrl, bookUrl);
    final id = _allocateId(key);
    final existing = _byId[id];
    final cleanTitle = title.trim().isEmpty
        ? (existing?.title ?? '未命名书籍')
        : title.trim();
    final updated = existing == null
        ? CustomBookRecord(
            id: id,
            sourceUrl: sourceUrl.trim(),
            sourceName: sourceName.trim(),
            bookUrl: bookUrl.trim(),
            title: cleanTitle,
            author: author.trim(),
            genre: genre.trim(),
            summary: summary.trim(),
            coverUrl: _preferNonEmpty(coverUrl, null),
            tocUrl: _preferNonEmpty(tocUrl, null),
            lastUpdate: _preferNonEmpty(lastUpdate, null),
            isComplete: isComplete,
          )
        : existing.copyWith(
            sourceName: sourceName.trim().isEmpty
                ? existing.sourceName
                : sourceName.trim(),
            title: cleanTitle,
            author: author.trim().isEmpty ? existing.author : author.trim(),
            genre: genre.trim().isEmpty ? existing.genre : genre.trim(),
            summary: summary.trim().isEmpty ? existing.summary : summary.trim(),
            coverUrl: _preferNonEmpty(coverUrl, existing.coverUrl),
            tocUrl: _preferNonEmpty(tocUrl, existing.tocUrl),
            lastUpdate: _preferNonEmpty(lastUpdate, existing.lastUpdate),
            isComplete: isComplete || existing.isComplete,
          );
    _byId[id] = updated;
    _byUrlKey[key] = id;
    await _persist();
    _changed();
    return updated.toNovel();
  }

  Future<List<NovelChapter>> updateChapters(
    int id,
    List<({String title, String url, bool isVolume})> items,
  ) async {
    await load();
    final record = _byId[id];
    if (record == null) {
      throw const FormatException('自定义书籍索引不存在，请重新搜索打开');
    }

    final existingByUrl = <String, int>{};
    for (final c in record.chapters) {
      existingByUrl.putIfAbsent(c.url, () => c.id);
    }

    var nextId = record.nextChapterId < 1 ? 1 : record.nextChapterId;
    final usedIds = <int>{};
    for (final existing in existingByUrl.values) {
      if (existing >= nextId) nextId = existing + 1;
    }

    var volumeId = 0;
    var volumeTitle = '';
    final updatedChapters = <CustomBookChapterRecord>[];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final cleanTitle = item.title.trim();
      final cleanUrl = item.url.trim();
      if (item.isVolume && cleanUrl.isEmpty) {
        volumeId++;
        volumeTitle = cleanTitle;
        continue;
      }
      if (cleanUrl.isEmpty) continue;

      var cid = existingByUrl[cleanUrl];
      if (cid == null || cid <= 0 || usedIds.contains(cid)) {
        while (usedIds.contains(nextId) || existingByUrl.containsValue(nextId)) {
          nextId++;
        }
        cid = nextId++;
      }
      usedIds.add(cid);
      updatedChapters.add(
        CustomBookChapterRecord(
          id: cid,
          title: cleanTitle.isEmpty ? '第 ${updatedChapters.length + 1} 章' : cleanTitle,
          url: cleanUrl,
          volumeId: volumeId,
          volumeTitle: volumeTitle,
        ),
      );
    }

    final updatedRecord = record.copyWith(
      chapters: List.unmodifiable(updatedChapters),
      nextChapterId: nextId,
    );
    _byId[id] = updatedRecord;
    await _persist();
    _changed();
    return List.unmodifiable([
      for (final c in updatedChapters) c.toNovelChapter(),
    ]);
  }

  static String? _preferNonEmpty(String? candidate, String? fallback) {
    final trimmed = candidate?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return fallback;
  }

  Future<void> _persist() {
    if (!_loaded) return Future.value();
    final payload = jsonEncode({
      'version': 1,
      'books': [for (final r in _byId.values) r.toJson()],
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
