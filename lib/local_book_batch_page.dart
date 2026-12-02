import 'package:flutter/widgets.dart';

import 'app_interactions.dart';
import 'library_state.dart';
import 'local_books.dart';

Future<void> openLocalBookBatch(
  BuildContext context, {
  required LocalBookStore books,
  required LibraryState library,
  Set<int> selected = const {},
}) async {
  showNovelFeedback(context, '当前公开源码构建暂未包含批量整理页');
}
