import 'package:flutter/cupertino.dart';

import 'app_ui.dart';
import 'catalog.dart';
import 'feature_pages.dart';
import 'library_state.dart';
import 'reading_report_range.dart';

class ReadingReportPage extends StatelessWidget {
  const ReadingReportPage({
    super.key,
    required this.state,
    required this.repository,
    this.now,
    this.initialRange,
  });

  final LibraryState state;
  final NovelRepository repository;
  final DateTime? now;
  final ReadingReportRange? initialRange;

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '阅读报告',
    code: 'STATISTICS / REPORT',
    child: const Center(
      child: ContentNotice(
        icon: CupertinoIcons.doc_richtext,
        title: '阅读报告导出页暂未启用',
        message: '可在统计页查看阅读时长与趋势图表。',
      ),
    ),
  );
}
