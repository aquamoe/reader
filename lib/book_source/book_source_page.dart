import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_interactions.dart';
import '../app_search_field.dart';
import '../app_ui.dart';
import '../book_source_badge.dart';
import '../feature_pages.dart';
import '../local_platform.dart';
import 'book_source_model.dart';
import 'book_source_store.dart';
import 'custom_book_source_repository.dart';

class BookSourcePage extends StatefulWidget {
  const BookSourcePage({
    super.key,
    required this.store,
    required this.repository,
    this.reduceMotion = false,
  });

  final BookSourceStore store;
  final CustomBookSourceRepository repository;
  final bool reduceMotion;

  @override
  State<BookSourcePage> createState() => _BookSourcePageState();
}

class _BookSourcePageState extends State<BookSourcePage> {
  final _filterController = TextEditingController();
  String _filter = '';

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_storeChanged);
    _filterController.addListener(() {
      final next = _filterController.text.trim().toLowerCase();
      if (next != _filter) setState(() => _filter = next);
    });
    if (!widget.store.loaded) {
      widget.store.load();
    }
  }

  void _storeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.store.removeListener(_storeChanged);
    _filterController.dispose();
    super.dispose();
  }

  List<LegadoBookSource> get _filteredSources {
    final all = widget.store.sources;
    if (_filter.isEmpty) return all;
    return all.where((source) {
      return source.bookSourceName.toLowerCase().contains(_filter) ||
          source.bookSourceUrl.toLowerCase().contains(_filter) ||
          (source.bookSourceGroup?.toLowerCase().contains(_filter) ?? false);
    }).toList();
  }

  Future<void> _openImportSheet() async {
    await showJellySheet<void>(
      context: context,
      reduceMotion: widget.reduceMotion,
      maxWidth: 520,
      builder: (sheetContext) => _ImportBookSourceSheet(
        store: widget.store,
        repository: widget.repository,
        onImported: (result) {
          if (!mounted) return;
          showNovelFeedback(
            context,
            '导入完成：新增 ${result.added}，更新 ${result.updated}'
            '${result.skipped > 0 ? '，跳过 ${result.skipped}' : ''}',
          );
        },
      ),
    );
  }

  Future<void> _openMoreSheet() async {
    await showJellySheet<void>(
      context: context,
      reduceMotion: widget.reduceMotion,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppText(
                '书源批量管理',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              GlassTextButton(
                onPressed: widget.store.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        await widget.store.setAllEnabled(true);
                        if (mounted) showNovelFeedback(context, '已启用全部书源');
                      },
                child: const AppText('全部启用'),
              ),
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: widget.store.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        await widget.store.setAllEnabled(false);
                        if (mounted) showNovelFeedback(context, '已禁用全部书源');
                      },
                child: const AppText('全部禁用'),
              ),
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: widget.store.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        await Clipboard.setData(
                          ClipboardData(text: widget.store.exportJson()),
                        );
                        if (mounted) {
                          showNovelFeedback(context, '已复制全部书源 JSON 到剪贴板');
                        }
                      },
                child: const AppText('复制全部书源 JSON'),
              ),
              if (LocalPlatform.fileActions) ...[
                const SizedBox(height: 8),
                GlassTextButton(
                  onPressed: widget.store.sources.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(sheet);
                          try {
                            final saved = await LocalPlatform.exportBackup(
                              widget.store.exportJson(),
                              'legado-book-sources.json',
                            );
                            if (mounted && saved) {
                              showNovelFeedback(context, '已导出书源 JSON 文件');
                            }
                          } catch (_) {
                            if (mounted) {
                              showNovelFeedback(context, '导出书源失败，请重试');
                            }
                          }
                        },
                  child: const AppText('导出为 JSON 文件'),
                ),
              ],
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: widget.store.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        final confirmed = await confirmNovelAction(
                          context,
                          title: '清空全部书源',
                          message: '将移除当前保存的所有自定义书源（已加入书架和缓存的书籍不受影响）。',
                          confirmLabel: '确认清空',
                          reduceMotion: widget.reduceMotion,
                        );
                        if (!confirmed) return;
                        await widget.store.clearAll();
                        if (mounted) showNovelFeedback(context, '已清空全部书源');
                      },
                haptic: HapticCue.warning,
                child: const AppText('清空全部书源'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTestSheet(LegadoBookSource source) async {
    await showJellySheet<void>(
      context: context,
      reduceMotion: widget.reduceMotion,
      maxWidth: 520,
      builder: (_) => _TestBookSourceSheet(
        source: source,
        repository: widget.repository,
      ),
    );
  }

  Future<void> _deleteSource(LegadoBookSource source) async {
    final confirmed = await confirmNovelAction(
      context,
      title: '删除书源',
      message: '确定移除「${source.bookSourceName}」吗？',
      confirmLabel: '删除',
      reduceMotion: widget.reduceMotion,
    );
    if (!confirmed) return;
    await widget.store.remove(source.bookSourceUrl);
    if (mounted) showNovelFeedback(context, '已删除「${source.bookSourceName}」');
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.store.sources;
    final filtered = _filteredSources;
    final enabledCount = widget.store.enabledSources.length;

    return ArchiveFeaturePage(
      title: '书源管理',
      code: 'SOURCE / LEGADO ENGINE',
      actions: [
        GlassIconButton(
          icon: CupertinoIcons.add,
          label: '导入书源',
          onPressed: _openImportSheet,
        ),
        const SizedBox(width: 8),
        GlassIconButton(
          icon: CupertinoIcons.ellipsis_circle,
          label: '更多操作',
          onPressed: _openMoreSheet,
        ),
      ],
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: featurePadding(context),
            children: [
              AppSearchField(
                controller: _filterController,
                hint: '筛选书源名称、分组或网址',
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: AppText(
                      all.isEmpty
                          ? '尚未导入自定义书源（兼容 Legado 常见 JSON 规则）'
                          : '共 ${all.length} 个书源 · 已启用 $enabledCount 个'
                                '${_filter.isEmpty ? '' : ' · 匹配 ${filtered.length} 个'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  GlassTextButton(
                    compact: true,
                    onPressed: _openImportSheet,
                    child: const AppText('导入书源'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (all.isEmpty)
                ContentNotice(
                  icon: CupertinoIcons.globe,
                  title: '还没有自定义书源',
                  message:
                      '支持直接导入 Legado（开源阅读）格式的 JSON 书源（支持 Jsoup 默认、CSS、JSONPath、XPath 及 ##正则##替换）。',
                  actionLabel: '立即导入',
                  onRetry: _openImportSheet,
                )
              else if (filtered.isEmpty)
                const ContentNotice(
                  icon: CupertinoIcons.search,
                  title: '没有匹配的书源',
                  message: '试试更换筛选关键词',
                )
              else
                for (final source in filtered) ...[
                  _buildSourceCard(context, source),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSourceCard(BuildContext context, LegadoBookSource source) {
    final colors = Theme.of(context).colorScheme;
    return ContentPanel(
      key: ValueKey('book-source-${source.bookSourceUrl}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: AppText(
                            source.bookSourceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (source.bookSourceGroup != null &&
                            source.bookSourceGroup!.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          BookSourceBadge(source.bookSourceGroup!),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    ArchiveCode(source.bookSourceUrl),
                  ],
                ),
              ),
              Switch.adaptive(
                value: source.enabled,
                onChanged: (value) =>
                    widget.store.setEnabled(source.bookSourceUrl, value),
              ),
            ],
          ),
          if (source.bookSourceComment != null &&
              source.bookSourceComment!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            AppText(
              source.bookSourceComment!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GlassTextButton(
                compact: true,
                onPressed: () => _openTestSheet(source),
                child: const AppText('测试'),
              ),
              GlassTextButton(
                compact: true,
                onPressed: () async {
                  final pretty = const JsonEncoder.withIndent(
                    '  ',
                  ).convert([source.toJson()]);
                  await Clipboard.setData(ClipboardData(text: pretty));
                  if (context.mounted) {
                    showNovelFeedback(context, '已复制书源 JSON');
                  }
                },
                child: const AppText('复制 JSON'),
              ),
              GlassTextButton(
                compact: true,
                haptic: HapticCue.warning,
                onPressed: () => _deleteSource(source),
                child: const AppText('删除'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImportBookSourceSheet extends StatefulWidget {
  const _ImportBookSourceSheet({
    required this.store,
    required this.repository,
    required this.onImported,
  });

  final BookSourceStore store;
  final CustomBookSourceRepository repository;
  final ValueChanged<({int added, int updated, int skipped})> onImported;

  @override
  State<_ImportBookSourceSheet> createState() => _ImportBookSourceSheetState();
}

class _ImportBookSourceSheetState extends State<_ImportBookSourceSheet> {
  final _urlController = TextEditingController();
  final _jsonController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _importFromJsonText() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.store.importJson(_jsonController.text);
      if (!mounted) return;
      Navigator.pop(context);
      widget.onImported(result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException ? error.message : error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromUrl() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.store.importFromUrl(
        _urlController.text,
        http: widget.repository.http,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onImported(result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException ? error.message : error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromFile() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final raw = await LocalPlatform.importBackup();
      if (raw == null || raw.trim().isEmpty) return;
      final result = await widget.store.importJson(raw);
      if (!mounted) return;
      Navigator.pop(context);
      widget.onImported(result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException ? error.message : '读取文件失败，请重试';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppText(
              '导入自定义书源',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            AppText(
              '兼容 Legado（开源阅读）标准 JSON 数组或单书源对象',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              AppText(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            const AppText(
              '方式一：网络链接导入',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _urlController,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: 'https://.../sources.json',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                GlassTextButton(
                  compact: true,
                  onPressed: _busy ? null : _importFromUrl,
                  child: AppText(_busy ? '正在处理…' : '从链接导入'),
                ),
                if (LocalPlatform.fileActions) ...[
                  const SizedBox(width: 8),
                  GlassTextButton(
                    compact: true,
                    onPressed: _busy ? null : _importFromFile,
                    child: const AppText('选择本地 JSON 文件'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            const AppText(
              '方式二：粘贴书源 JSON',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _jsonController,
              enabled: !_busy,
              minLines: 5,
              maxLines: 9,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                hintText: '粘贴 Legado 书源 JSON 内容…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                GlassTextButton(
                  compact: true,
                  onPressed: _busy
                      ? null
                      : () async {
                          final data = await Clipboard.getData('text/plain');
                          final text = data?.text;
                          if (text != null && text.trim().isNotEmpty) {
                            _jsonController.text = text;
                          }
                        },
                  child: const AppText('从剪贴板粘贴'),
                ),
                GlassTextButton(
                  compact: true,
                  onPressed: _busy
                      ? null
                      : () {
                          _jsonController.text =
                              sampleLegadoBookSourceTemplate;
                        },
                  child: const AppText('填入示例模板'),
                ),
                GlassTextButton(
                  compact: true,
                  onPressed: _busy ? null : _importFromJsonText,
                  child: const AppText('导入 JSON'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TestBookSourceSheet extends StatefulWidget {
  const _TestBookSourceSheet({
    required this.source,
    required this.repository,
  });

  final LegadoBookSource source;
  final CustomBookSourceRepository repository;

  @override
  State<_TestBookSourceSheet> createState() => _TestBookSourceSheetState();
}

class _TestBookSourceSheetState extends State<_TestBookSourceSheet> {
  final _keywordController = TextEditingController(text: '我的');
  bool _running = false;
  BookSourceTestReport? _report;

  @override
  void dispose() {
    _keywordController.dispose();
    super.dispose();
  }

  Future<void> _runTest() async {
    if (_running) return;
    setState(() => _running = true);
    final result = await widget.repository.testSource(
      widget.source,
      _keywordController.text,
    );
    if (mounted) {
      setState(() {
        _running = false;
        _report = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final report = _report;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppText(
              '测试书源 · ${widget.source.bookSourceName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _keywordController,
                    enabled: !_running,
                    decoration: const InputDecoration(
                      labelText: '测试关键词',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _runTest(),
                  ),
                ),
                const SizedBox(width: 10),
                GlassTextButton(
                  onPressed: _running ? null : _runTest,
                  child: AppText(_running ? '测试中…' : '开始测试'),
                ),
              ],
            ),
            if (report != null) ...[
              const SizedBox(height: 16),
              ContentPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      report.success
                          ? '测试通过（耗时 ${report.elapsedMs} ms）'
                          : '测试未通过（耗时 ${report.elapsedMs} ms）',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: report.success
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (report.error != null)
                      AppText(report.error!)
                    else ...[
                      AppText('搜索命中：${report.searchCount} 本'),
                      if (report.firstBookTitle != null)
                        AppText(
                          '首本书籍：${report.firstBookTitle}'
                          '${report.firstBookAuthor?.isNotEmpty == true ? ' · ${report.firstBookAuthor}' : ''}',
                        ),
                      AppText('解析目录：${report.chapterCount} 章'),
                      if (report.contentPreview != null &&
                          report.contentPreview!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const AppText(
                          '首章正文预览：',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        AppText(
                          report.contentPreview!,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
