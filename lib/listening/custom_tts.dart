import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'models.dart';

class CustomSpeechConfig {
  const CustomSpeechConfig({
    required this.namespace,
    required this.voiceId,
    required this.locale,
    required this.voice,
  });

  final String namespace;
  final String voiceId;
  final String locale;
  final SpeechVoice voice;
}

class CustomSpeechSettings extends ChangeNotifier {
  CustomSpeechConfig? get config => null;

  Future<void> load() async {}
}

class CustomSpeechClient {
  const CustomSpeechClient();

  Future<Uint8List> synthesize(
    String text,
    CustomSpeechConfig config,
    SpeechCancellation cancellation,
  ) => Future.error(const SpeechFailure('当前公开源码构建未启用自定义语音接口'));
}
