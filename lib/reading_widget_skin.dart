enum ReadingWidgetSkin {
  original('默认'),
  seasons('四季'),
  archive('档案'),
  night('夜色'),
  film('胶片'),
  paper('纸页');

  const ReadingWidgetSkin(this.label);
  final String label;

  static ReadingWidgetSkin fromId(String? id) =>
      values.where((v) => v.name == id).firstOrNull ?? original;
}

int readingDailyGoal(int? minutes) =>
    minutes == null || minutes <= 0 ? 0 : minutes.clamp(1, 1440);

String readingGoalCaption(int goalMinutes, int? todaySeconds) {
  final goal = readingDailyGoal(goalMinutes);
  if (goal == 0) return '按自己的节奏阅读';
  final todayMinutes = (todaySeconds ?? 0) ~/ 60;
  return todayMinutes >= goal
      ? '今日已完成 $goal 分钟阅读目标'
      : '今日已读 $todayMinutes / $goal 分钟';
}
