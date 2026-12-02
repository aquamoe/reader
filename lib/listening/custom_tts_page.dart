import 'package:flutter/cupertino.dart';

import '../app_ui.dart';
import '../feature_pages.dart';
import 'controller.dart';
import 'custom_tts.dart';

class CustomSpeechPage extends StatelessWidget {
  const CustomSpeechPage({
    super.key,
    required this.settings,
    required this.controller,
  });

  final CustomSpeechSettings settings;
  final ListeningController controller;

  @override
  Widget build(BuildContext context) => ArchiveFeaturePage(
    title: '自定义语音接口',
    code: 'LISTENING / CUSTOM',
    child: const Center(
      child: ContentNotice(
        icon: CupertinoIcons.waveform,
        title: '自定义语音接口暂未启用',
        message: '可继续使用内置 Edge 或系统语音朗读。',
      ),
    ),
  );
}
