import 'book_documents.dart';
import 'local_import_batch.dart';

class LocalScanResult {
  const LocalScanResult({
    required this.report,
    required this.total,
    required this.unchanged,
    this.warnings = const [],
    this.pending = 0,
  });

  final LocalImportReport report;
  final int total;
  final int unchanged;
  final List<String> warnings;
  final int pending;

  String get summary => report.summary;
}

Future<LocalScanResult> scanLocalBooks({
  required BookDocuments documents,
  required BookScanSnapshot snapshot,
  required Set<String> selectedTokens,
  bool linkText = false,
  required Future<LocalImportReport> Function(BookDocumentSelection source)
  importSource,
  bool Function()? current,
  void Function(int done, int total)? onProgress,
}) async {
  final targets = [
    for (final entry in snapshot.books)
      if (selectedTokens.contains(entry.token)) entry,
  ];
  final bookIds = <int>[];
  final failures = <LocalImportFailure>[];
  final notices = <LocalImportNotice>[];
  var added = 0;
  var existing = 0;
  var done = 0;

  try {
    for (final entry in targets) {
      if (current != null && !current()) break;
      try {
        final selection = linkText
            ? await documents.linkScanBook(entry.token)
            : await documents.stageScanBook(entry.token);
        final part = await importSource(selection);
        for (final id in part.bookIds) {
          if (!bookIds.contains(id)) bookIds.add(id);
        }
        added += part.added;
        existing += part.existing;
        failures.addAll(part.failures);
        notices.addAll(part.notices);
        if (part.failures.isEmpty) {
          await documents.markScanBook(entry.token);
        }
      } catch (error) {
        failures.add((
          name: entry.name,
          message: error is FormatException ? error.message : error.toString(),
        ));
      } finally {
        done++;
        onProgress?.call(done, targets.length);
      }
    }
  } finally {
    await documents.finishBookScan();
  }

  return LocalScanResult(
    report: LocalImportReport(
      bookIds: List.unmodifiable(bookIds),
      added: added,
      existing: existing,
      failures: List.unmodifiable(failures),
      notices: List.unmodifiable(notices),
    ),
    total: snapshot.total,
    unchanged: snapshot.unchanged,
    warnings: snapshot.warnings,
    pending: targets.length - done,
  );
}
