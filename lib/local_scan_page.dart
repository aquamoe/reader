import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'book_documents.dart';
import 'feature_pages.dart';
import 'local_book_scanner.dart';

class LocalScanPage extends StatelessWidget {
  const LocalScanPage({
    super.key,
    required this.documents,
    required this.changes,
    required this.isBusy,
    required this.progress,
    required this.result,
    required this.failure,
    required this.onScan,
  });

  final BookDocuments documents;
  final Listenable changes;
  final bool Function() isBusy;
  final (int, int)? Function() progress;
  final LocalScanResult? Function() result;
  final String? Function() failure;
  final Future<void> Function(BuildContext context) onScan;

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '目录扫描',
    code: 'LOCAL / SCAN',
    child: AnimatedBuilder(
      animation: changes,
      builder: (context, _) {
        final busy = isBusy();
        final currentProgress = progress();
        final scanResult = result();
        final error = failure();
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: featurePadding(context),
              children: [
                ContentNotice(
                  icon: CupertinoIcons.folder_badge_plus,
                  title: busy
                      ? (currentProgress == null
                            ? '正在扫描目录…'
                            : '正在导入 ${currentProgress.$1} / ${currentProgress.$2}')
                      : scanResult != null
                      ? scanResult.summary
                      : '扫描指定目录并导入本地书籍',
                  message: error ?? '选择需要扫描的本地目录，快速导入 TXT 与 EPUB 书籍。',
                  actionLabel: busy ? '扫描中…' : '开始扫描',
                  onRetry: busy ? null : () => onScan(context),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
