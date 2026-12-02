import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'catalog.dart';
import 'lan_reading_sync.dart';
import 'library_state.dart';

class LanSyncScope extends InheritedWidget {
  const LanSyncScope({
    super.key,
    required this.sync,
    required super.child,
  });

  final LanReadingSync? sync;

  static LanReadingSync? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LanSyncScope>()?.sync;

  @override
  bool updateShouldNotify(LanSyncScope oldWidget) =>
      !identical(sync, oldWidget.sync);
}

class LanHandoffMonitor extends StatelessWidget {
  const LanHandoffMonitor({
    super.key,
    required this.handoff,
    required this.onContinue,
    required this.reduceMotion,
    this.noticeWrapper,
    required this.child,
  });

  final LanHandoff? handoff;
  final Future<void> Function(LanHandoffReceipt) onContinue;
  final bool reduceMotion;
  final Widget Function(Widget)? noticeWrapper;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class LanSendBookSheet extends StatelessWidget {
  const LanSendBookSheet({
    super.key,
    required this.sync,
    required this.book,
    required this.position,
    this.reduceMotion = false,
  });

  final LanReadingSync sync;
  final Novel book;
  final ReadingPosition position;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppText(
            '局域网续读',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const AppText('当前公开源码构建未包含局域网续读模块。'),
          const SizedBox(height: 20),
          GlassTextButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('关闭'),
          ),
        ],
      ),
    ),
  );
}
