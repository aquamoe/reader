import 'package:flutter/widgets.dart';

import 'book_source_store.dart';
import 'custom_book_registry.dart';
import 'custom_book_source_repository.dart';

class BookSourceScope extends InheritedWidget {
  const BookSourceScope({
    super.key,
    required this.store,
    required this.registry,
    required this.repository,
    required super.child,
  });

  final BookSourceStore store;
  final CustomBookRegistry registry;
  final CustomBookSourceRepository repository;

  static BookSourceScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BookSourceScope>();

  @override
  bool updateShouldNotify(BookSourceScope oldWidget) =>
      !identical(store, oldWidget.store) ||
      !identical(registry, oldWidget.registry) ||
      !identical(repository, oldWidget.repository);
}
