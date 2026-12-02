import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'app_ui.dart';
import 'book_documents.dart';
import 'feature_pages.dart';

class LocalScanSelection extends StatefulWidget {
  const LocalScanSelection({super.key, required this.snapshot});

  final BookScanSnapshot snapshot;

  @override
  State<LocalScanSelection> createState() => _LocalScanSelectionState();
}

class _LocalScanSelectionState extends State<LocalScanSelection> {
  late final Set<String> _selected = {
    for (final book in widget.snapshot.books) book.token,
  };

  @override
  Widget build(BuildContext context) {
    final books = widget.snapshot.books;
    return ArchiveFeaturePage(
      title: '选择待导入书籍',
      code: 'LOCAL / SCAN',
      actions: [
        GlassTextButton(
          compact: true,
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(context, Set<String>.unmodifiable(_selected)),
          child: AppText('导入 (${_selected.length})'),
        ),
      ],
      child: ListView.separated(
        padding: featurePadding(context),
        itemCount: books.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = books[index];
          final checked = _selected.contains(item.token);
          return ContentPanel(
            onTap: () => setState(() {
              if (checked) {
                _selected.remove(item.token);
              } else {
                _selected.add(item.token);
              }
            }),
            child: Row(
              children: [
                Expanded(child: AppText(item.name)),
                const SizedBox(width: 12),
                ArchiveIcon(
                  checked
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
