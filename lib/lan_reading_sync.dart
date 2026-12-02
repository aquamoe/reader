import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';
import 'library_state.dart';
import 'local_books.dart';

class LanHandoffReceipt {
  const LanHandoffReceipt({this.online});
  final Object? online;
}

class LanHandoffResolved {
  const LanHandoffResolved({required this.book, required this.position});
  final Novel book;
  final ReadingPosition position;
}

class LanHandoff extends ChangeNotifier {
  LanHandoffReceipt? get received => null;

  Future<LanHandoffResolved> resolveReceipt(LanHandoffReceipt receipt) =>
      Future.error(const FormatException('当前公开源码构建未启用局域网续读'));

  void dismissReceipt() {}
}

class LanReadingSync extends ChangeNotifier {
  LanReadingSync({
    required this.state,
    required this.preferences,
    required this.books,
    required this.repository,
  });

  final LibraryState state;
  final SharedPreferences preferences;
  final LocalBookStore? books;
  final NovelRepository repository;
  final LanHandoff handoff = LanHandoff();

  Future<void> initialize() async {}

  @override
  void dispose() {
    handoff.dispose();
    super.dispose();
  }
}
