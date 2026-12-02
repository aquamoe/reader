import 'book_documents.dart';
import 'catalog.dart';
import 'local_books.dart';

typedef LocalImportNotice = ({String name, String message});
typedef LocalImportFailure = ({String name, String message});

class LocalImportReport {
  const LocalImportReport({
    required this.bookIds,
    required this.added,
    required this.existing,
    this.failures = const [],
    this.notices = const [],
  });

  final List<int> bookIds;
  final int added;
  final int existing;
  final List<LocalImportFailure> failures;
  final List<LocalImportNotice> notices;

  String get summary {
    final parts = <String>[
      if (added > 0) '新增 $added 本',
      if (existing > 0) '已存在 $existing 本',
      if (failures.isNotEmpty) '失败 ${failures.length} 本',
    ];
    return parts.isEmpty ? '没有导入书籍' : '导入完成：${parts.join(' · ')}';
  }
}

class LocalImportGroup {
  const LocalImportGroup({
    required this.seed,
    required this.title,
    required this.volumes,
    this.targetId,
    this.needsTarget = false,
  });

  final int seed;
  final String title;
  final List<({int bookId, String title})> volumes;
  final int? targetId;
  final bool needsTarget;
}

List<LocalImportGroup> localImportGroups(
  LocalBookStore books,
  Iterable<int> bookIds,
) => const [];

Future<LocalImportReport> importLocalDocuments({
  required List<BookDocumentSelection> selections,
  required BookDocuments documents,
  required LocalBookStore books,
  required Future<Novel> Function(String name, String path) importFile,
  Future<Novel> Function(BookDocumentSelection selection)? importSelection,
  bool releaseSources = false,
  void Function(Iterable<BookDocumentSelection>)? onCleanupFailed,
  void Function(int done, int total)? onProgress,
}) async {
  final existingIds = {for (final book in books.books) book.id};
  final bookIds = <int>[];
  final seenBookIds = <int>{};
  final failures = <LocalImportFailure>[];
  var added = 0;
  var existing = 0;

  final total = selections.length;
  var done = 0;
  final toRelease = <BookDocumentSelection>[];

  for (final raw in selections) {
    BookDocumentSelection staged = raw;
    try {
      staged = await documents.stageForImport(raw);
      toRelease.add(staged);
      if (staged.error != null) {
        failures.add((name: staged.name, message: staged.error!));
      } else {
        final prepared = await documents.prepareBook(staged);
        for (final item in prepared) {
          toRelease.add(item);
          if (item.error != null) {
            failures.add((name: item.name, message: item.error!));
            continue;
          }
          try {
            final novel = importSelection != null
                ? await importSelection(item)
                : await importFile(item.name, item.path!);
            if (seenBookIds.add(novel.id)) {
              bookIds.add(novel.id);
              if (existingIds.contains(novel.id)) {
                existing++;
              } else {
                added++;
              }
            }
          } catch (error) {
            failures.add((
              name: item.name,
              message: error is FormatException
                  ? error.message
                  : error.toString(),
            ));
          }
        }
      }
    } catch (error) {
      failures.add((
        name: staged.name,
        message: error is FormatException ? error.message : error.toString(),
      ));
    } finally {
      done++;
      onProgress?.call(done, total);
    }
  }

  if (releaseSources && toRelease.isNotEmpty) {
    try {
      await documents.releaseBooks(toRelease);
    } catch (_) {
      onCleanupFailed?.call(toRelease);
    }
  }

  return LocalImportReport(
    bookIds: List.unmodifiable(bookIds),
    added: added,
    existing: existing,
    failures: List.unmodifiable(failures),
  );
}
