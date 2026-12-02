import 'package:flutter/cupertino.dart';

import 'app_ui.dart';
import 'feature_pages.dart';
import 'lan_reading_sync.dart';

class LanReadingPage extends StatelessWidget {
  const LanReadingPage({
    super.key,
    required this.sync,
    this.reduceMotion = false,
  });

  final LanReadingSync sync;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '局域网续读',
    code: 'SYNC / NEARBY',
    child: const Center(
      child: ContentNotice(
        icon: CupertinoIcons.wifi,
        title: '局域网续读暂未启用',
        message: '当前公开源码构建仅保留兼容占位页。',
      ),
    ),
  );
}
