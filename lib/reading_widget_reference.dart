import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'reading_widget_snapshot.dart';

enum ReadingDesktopSize { small, medium, large }

class ReadingDesktopCard extends StatelessWidget {
  const ReadingDesktopCard({
    super.key,
    required this.data,
    required this.size,
    required this.brightness,
    this.quoteText,
    this.quoteSource = '',
    this.quoteCount = 0,
  });

  final ReadingWidgetSnapshot data;
  final ReadingDesktopSize size;
  final Brightness brightness;
  final String? quoteText;
  final String quoteSource;
  final int quoteCount;

  @override
  Widget build(BuildContext context) {
    final dark = brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF181A1B) : const Color(0xFFF4F0E6);
    final fg = dark ? const Color(0xFFF6F1E6) : const Color(0xFF272C29);
    final width = size == ReadingDesktopSize.small ? 170.0 : 364.0;
    final height = size == ReadingDesktopSize.large ? 364.0 : 170.0;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          AppText(
            data.design.label,
            style: TextStyle(
              color: fg,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (quoteText != null && quoteText!.isNotEmpty)
            AppText(
              quoteText!,
              maxLines: size == ReadingDesktopSize.large ? 6 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontSize: 13, height: 1.45),
            )
          else
            AppText(
              '今日阅读 ${widgetMinutes(data.verifiedTodaySeconds)} 分钟',
              style: TextStyle(
                color: fg,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (quoteSource.isNotEmpty)
            AppText(
              quoteSource,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg.withValues(alpha: 0.7),
                fontSize: 11,
              ),
            ),
        ],
      ),
    );
  }
}
