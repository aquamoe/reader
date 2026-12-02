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
import 'book_source_cookie_jar.dart';
import 'book_source_model.dart';
import 'book_source_scope.dart';
import 'book_source_store.dart';
import 'book_source_web_helper.dart';
import 'custom_book_source_repository.dart';
import 'rss_source_page.dart';
import 'rss_source_store.dart';

enum _SourceFilterMode { all, enabled, disabled, failed }

class BookSourcePage extends StatefulWidget {
  const BookSourcePage({
    super.key,
    required this.store,
    required this.repository,
    this.rssStore,
    this.cookieJar,
    this.reduceMotion = false,
  });

  final BookSourceStore store;
  final CustomBookSourceRepository repository;
  final RssSourceStore? rssStore;
  final BookSourceCookieJar? cookieJar;
  final bool reduceMotion;

  @override
  State<BookSourcePage> createState() => _BookSourcePageState();
}

class _BookSourcePageState extends State<BookSourcePage> {
  final _filterController = TextEditingController();
  String _filter = '';
  _SourceFilterMode _statusFilter = _SourceFilterMode.all;
  String? _groupFilter;
  bool _selecting = false;
  final Set<String> _selectedKeys = {};

  final Map<String, BookSourceTestReport> _testResults = {};
  bool _batchTesting = false;
  bool _cancelBatchTest = false;
  int _batchDone = 0;
  int _batchTotal = 0;
  String _batchCurrentName = '';

  RssSourceStore? get _resolvedRssStore =>
      widget.rssStore ?? BookSourceScope.maybeOf(context)?.rssStore;

  BookSourceCookieJar? get _resolvedCookieJar =>
      widget.cookieJar ?? BookSourceScope.maybeOf(context)?.cookieJar;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_storeChanged);
    widget.cookieJar?.addListener(_storeChanged);
    _filterController.addListener(() {
      final next = _filterController.text.trim().toLowerCase();
      if (next != _filter) setState(() => _filter = next);
    });
    if (!widget.store.loaded) {
      widget.store.load();
    }
    if (widget.cookieJar != null && !widget.cookieJar!.loaded) {
      widget.cookieJar!.load();
    }
  }

  void _storeChanged() {
    if (!mounted) return;
    final validKeys = {
      for (final s in widget.store.sources)
        BookSourceStore.normalizeSourceKey(s.bookSourceUrl),
    };
    _selectedKeys.removeWhere((k) => !validKeys.contains(k));
    setState(() {});
  }

  @override
  void dispose() {
    widget.store.removeListener(_storeChanged);
    widget.cookieJar?.removeListener(_storeChanged);
    _filterController.dispose();
    super.dispose();
  }

  List<LegadoBookSource> get _filteredSources {
    final all = widget.store.sources;
    return all.where((source) {
      final key = BookSourceStore.normalizeSourceKey(source.bookSourceUrl);
      if (_statusFilter == _SourceFilterMode.enabled && !source.enabled) {
        return false;
      }
      if (_statusFilter == _SourceFilterMode.disabled && source.enabled) {
        return false;
      }
      if (_statusFilter == _SourceFilterMode.failed) {
        final report = _testResults[key];
        if (report == null || report.success) return false;
      }
      if (_groupFilter != null) {
        final groups = (source.bookSourceGroup ?? '')
            .split(RegExp(r'[,，;；]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty);
        if (!groups.contains(_groupFilter)) return false;
      }
      if (_filter.isEmpty) return true;
      return source.bookSourceName.toLowerCase().contains(_filter) ||
          source.bookSourceUrl.toLowerCase().contains(_filter) ||
          (source.bookSourceGroup?.toLowerCase().contains(_filter) ?? false);
    }).toList();
  }

  int get _failedCount =>
      _testResults.values.where((r) => !r.success).length;

  void _toggleSelection(LegadoBookSource source) {
    final key = BookSourceStore.normalizeSourceKey(source.bookSourceUrl);
    setState(() {
      if (_selectedKeys.contains(key)) {
        _selectedKeys.remove(key);
      } else {
        _selectedKeys.add(key);
      }
    });
  }

  void _enterSelectionWith(LegadoBookSource source) {
    final key = BookSourceStore.normalizeSourceKey(source.bookSourceUrl);
    setState(() {
      _selecting = true;
      _selectedKeys.add(key);
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selectedKeys.clear();
    });
  }

  void _selectAllFiltered(List<LegadoBookSource> filtered) {
    setState(() {
      for (final s in filtered) {
        _selectedKeys.add(BookSourceStore.normalizeSourceKey(s.bookSourceUrl));
      }
    });
  }

  void _invertSelection(List<LegadoBookSource> filtered) {
    setState(() {
      for (final s in filtered) {
        final key = BookSourceStore.normalizeSourceKey(s.bookSourceUrl);
        if (_selectedKeys.contains(key)) {
          _selectedKeys.remove(key);
        } else {
          _selectedKeys.add(key);
        }
      }
    });
  }

  void _selectFailedSources() {
    setState(() {
      _selecting = true;
      for (final source in widget.store.sources) {
        final key = BookSourceStore.normalizeSourceKey(source.bookSourceUrl);
        final report = _testResults[key];
        if (report != null && !report.success) {
          _selectedKeys.add(key);
        }
      }
    });
  }

  Future<void> _batchSetEnabled(bool enabled) async {
    if (_selectedKeys.isEmpty) return;
    await widget.store.setManyEnabled(_selectedKeys, enabled);
    if (mounted) {
      showNovelFeedback(
        context,
        enabled
            ? '已启用 ${_selectedKeys.length} 个书源'
            : '已禁用 ${_selectedKeys.length} 个书源',
      );
    }
  }

  Future<void> _batchExport() async {
    if (_selectedKeys.isEmpty) return;
    final json = widget.store.exportSelectedJson(_selectedKeys);
    await Clipboard.setData(ClipboardData(text: json));
    if (mounted) {
      showNovelFeedback(context, '已复制 ${_selectedKeys.length} 个书源 JSON 到剪贴板');
    }
  }

  Future<void> _batchDelete() async {
    if (_selectedKeys.isEmpty) return;
    final count = _selectedKeys.length;
    final confirmed = await confirmNovelAction(
      context,
      title: '批量删除书源',
      message: '确定删除选中的 $count 个书源吗？（已加入书架和缓存的书籍不受影响）',
      confirmLabel: '删除 $count 项',
      reduceMotion: widget.reduceMotion,
    );
    if (!confirmed) return;
    final removedKeys = _selectedKeys.toList();
    final removed = await widget.store.removeMany(removedKeys);
    if (!mounted) return;
    for (final key in removedKeys) {
      _testResults.remove(key);
    }
    _exitSelection();
    showNovelFeedback(context, '已批量删除 $removed 个书源');
  }

  Future<void> _runBatchTest(List<LegadoBookSource> targets) async {
    if (_batchTesting || targets.isEmpty) return;
    setState(() {
      _batchTesting = true;
      _cancelBatchTest = false;
      _batchDone = 0;
      _batchTotal = targets.length;
      _batchCurrentName = targets.first.bookSourceName;
    });
    var passed = 0;
    for (final source in targets) {
      if (_cancelBatchTest || !mounted) break;
      setState(() => _batchCurrentName = source.bookSourceName);
      final report = await widget.repository.testSource(source, '我的');
      if (!mounted) break;
      final key = BookSourceStore.normalizeSourceKey(source.bookSourceUrl);
      _testResults[key] = report;
      if (report.success) passed++;
      setState(() => _batchDone++);
    }
    if (!mounted) return;
    final done = _batchDone;
    setState(() => _batchTesting = false);
    showNovelFeedback(
      context,
      '批量测试完成：共测 $done 个，通过 $passed 个，失败 ${done - passed} 个',
    );
  }

  Future<void> _openImportSheet() async {
    await showJellySheet<void>(
      context: context,
      reduceMotion: widget.reduceMotion,
      maxWidth: 520,
      builder: (_) => _ImportBookSourceSheet(
        store: widget.store,
        rssStore: _resolvedRssStore,
        repository: widget.repository,
        onImported: (message) {
          if (!mounted) return;
          showNovelFeedback(context, message);
        },
      ),
    );
  }

  Future<void> _openRssSources() async {
    final rss = _resolvedRssStore;
    final cookie = _resolvedCookieJar;
    if (rss == null || cookie == null) return;
    await pushNovelPage<void>(
      context,
      RssSourcePage(
        rssStore: rss,
        bookStore: widget.store,
        repository: widget.repository,
        cookieJar: cookie,
        reduceMotion: widget.reduceMotion,
      ),
      reduceMotion: widget.reduceMotion,
    );
  }

  Future<void> _openMoreSheet() async {
    final filtered = _filteredSources;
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
                    : () {
                        Navigator.pop(sheet);
                        setState(() => _selecting = true);
                      },
                child: const AppText('进入多选批量管理（批量删/启/停）'),
              ),
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: filtered.isEmpty || _batchTesting
                    ? null
                    : () {
                        Navigator.pop(sheet);
                        _runBatchTest(filtered);
                      },
                child: AppText('批量测试当前列表（${filtered.length} 个）'),
              ),
              const SizedBox(height: 8),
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
                        _testResults.clear();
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
        cookieJar: _resolvedCookieJar,
        bookStore: widget.store,
        rssStore: _resolvedRssStore,
        onReport: (report) {
          if (mounted) {
            setState(() {
              _testResults[
                  BookSourceStore.normalizeSourceKey(source.bookSourceUrl)] =
                  report;
            });
          }
        },
      ),
    );
  }

  Future<void> _openCookieSheet(LegadoBookSource source) async {
    final jar = _resolvedCookieJar;
    if (jar == null) return;
    final target = source.loginUrl?.isNotEmpty == true
        ? source.loginUrl!
        : source.bookSourceUrl;
    await showSourceCookieSheet(
      context,
      sourceName: source.bookSourceName,
      targetUrl: target,
      headers: source.parsedHeaders,
      cookieJar: jar,
      bookStore: widget.store,
      rssStore: _resolvedRssStore,
      http: widget.repository.http,
      reduceMotion: widget.reduceMotion,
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
    _testResults.remove(BookSourceStore.normalizeSourceKey(source.bookSourceUrl));
    if (mounted) showNovelFeedback(context, '已删除「${source.bookSourceName}」');
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.store.sources;
    final filtered = _filteredSources;
    final groups = widget.store.groups;
    final enabledCount = widget.store.enabledSources.length;
    final failedCount = _failedCount;

    return ArchiveFeaturePage(
      title: '书源管理',
      code: 'SOURCE / LEGADO ENGINE',
      actions: [
        if (_resolvedRssStore != null && _resolvedCookieJar != null) ...[
          GlassIconButton(
            icon: CupertinoIcons.news,
            label: '订阅源',
            onPressed: _openRssSources,
          ),
          const SizedBox(width: 8),
        ],
        GlassIconButton(
          icon: _selecting
              ? CupertinoIcons.xmark_circle
              : CupertinoIcons.checkmark_circle,
          label: _selecting ? '退出多选' : '多选',
          onPressed: () =>
              _selecting ? _exitSelection() : setState(() => _selecting = true),
        ),
        const SizedBox(width: 8),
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
              const SizedBox(height: 12),
              if (all.isNotEmpty) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      GlassTextButton(
                        compact: true,
                        selected:
                            _statusFilter == _SourceFilterMode.all &&
                            _groupFilter == null,
                        onPressed: () => setState(() {
                          _statusFilter = _SourceFilterMode.all;
                          _groupFilter = null;
                        }),
                        child: AppText('全部 (${all.length})'),
                      ),
                      const SizedBox(width: 8),
                      GlassTextButton(
                        compact: true,
                        selected: _statusFilter == _SourceFilterMode.enabled,
                        onPressed: () => setState(
                          () => _statusFilter = _SourceFilterMode.enabled,
                        ),
                        child: AppText('已启用 ($enabledCount)'),
                      ),
                      const SizedBox(width: 8),
                      GlassTextButton(
                        compact: true,
                        selected: _statusFilter == _SourceFilterMode.disabled,
                        onPressed: () => setState(
                          () => _statusFilter = _SourceFilterMode.disabled,
                        ),
                        child: AppText('已禁用 (${all.length - enabledCount})'),
                      ),
                      if (failedCount > 0) ...[
                        const SizedBox(width: 8),
                        GlassTextButton(
                          compact: true,
                          selected: _statusFilter == _SourceFilterMode.failed,
                          onPressed: () => setState(
                            () => _statusFilter = _SourceFilterMode.failed,
                          ),
                          child: AppText('测试失败 ($failedCount)'),
                        ),
                      ],
                      for (final group in groups) ...[
                        const SizedBox(width: 8),
                        GlassTextButton(
                          compact: true,
                          selected: _groupFilter == group,
                          onPressed: () => setState(
                            () => _groupFilter =
                                _groupFilter == group ? null : group,
                          ),
                          child: AppText(group),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_batchTesting) ...[
                ContentPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: AppText(
                              '正在批量测试 $_batchDone / $_batchTotal · $_batchCurrentName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          GlassTextButton(
                            compact: true,
                            onPressed: () =>
                                setState(() => _cancelBatchTest = true),
                            child: const AppText('停止'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _batchTotal > 0 ? _batchDone / _batchTotal : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_selecting) ...[
                _buildBatchToolbar(context, filtered, failedCount),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    child: AppText(
                      all.isEmpty
                          ? '尚未导入自定义书源（兼容 Legado 常见 JSON 规则）'
                          : '共 ${all.length} 个书源 · 已启用 $enabledCount 个'
                                '${filtered.length != all.length ? ' · 当前显示 ${filtered.length} 个' : ''}'
                                ' · 长按卡片可多选',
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
                      '支持直接导入 Legado（开源阅读）格式的 JSON 书源或订阅源（支持 Jsoup/CSS/JSONPath/XPath、内置网页验证与批量管理）。',
                  actionLabel: '立即导入',
                  onRetry: _openImportSheet,
                )
              else if (filtered.isEmpty)
                const ContentNotice(
                  icon: CupertinoIcons.search,
                  title: '没有匹配的书源',
                  message: '试试更换筛选关键词或分组条件',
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

  Widget _buildBatchToolbar(
    BuildContext context,
    List<LegadoBookSource> filtered,
    int failedCount,
  ) {
    final selectedCount = _selectedKeys.length;
    final selectedSources = [
      for (final s in widget.store.sources)
        if (_selectedKeys.contains(
          BookSourceStore.normalizeSourceKey(s.bookSourceUrl),
        ))
          s,
    ];
    return ContentPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  '已选择 $selectedCount 项（当前列表 ${filtered.length} 项）',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              GlassTextButton(
                compact: true,
                onPressed: _exitSelection,
                child: const AppText('完成'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GlassTextButton(
                compact: true,
                onPressed: filtered.isEmpty
                    ? null
                    : () => _selectAllFiltered(filtered),
                child: const AppText('全选当前'),
              ),
              GlassTextButton(
                compact: true,
                onPressed: filtered.isEmpty
                    ? null
                    : () => _invertSelection(filtered),
                child: const AppText('反选'),
              ),
              if (failedCount > 0)
                GlassTextButton(
                  compact: true,
                  onPressed: _selectFailedSources,
                  child: AppText('选中失败 ($failedCount)'),
                ),
              GlassTextButton(
                compact: true,
                onPressed: selectedCount == 0
                    ? null
                    : () => _batchSetEnabled(true),
                child: const AppText('批量启用'),
              ),
              GlassTextButton(
                compact: true,
                onPressed: selectedCount == 0
                    ? null
                    : () => _batchSetEnabled(false),
                child: const AppText('批量禁用'),
              ),
              GlassTextButton(
                compact: true,
                onPressed: selectedSources.isEmpty || _batchTesting
                    ? null
                    : () => _runBatchTest(selectedSources),
                child: const AppText('批量测试'),
              ),
              GlassTextButton(
                compact: true,
                onPressed: selectedCount == 0 ? null : _batchExport,
                child: const AppText('导出选中'),
              ),
              GlassTextButton(
                compact: true,
                haptic: HapticCue.warning,
                onPressed: selectedCount == 0 ? null : _batchDelete,
                child: AppText(
                  selectedCount == 0 ? '批量删除' : '批量删除 ($selectedCount)',
                  style: TextStyle(
                    color: selectedCount == 0
                        ? null
                        : Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSourceCard(BuildContext context, LegadoBookSource source) {
    final colors = Theme.of(context).colorScheme;
    final key = BookSourceStore.normalizeSourceKey(source.bookSourceUrl);
    final selected = _selectedKeys.contains(key);
    final report = _testResults[key];
    final cookieTarget = source.loginUrl?.isNotEmpty == true
        ? source.loginUrl!
        : source.bookSourceUrl;
    final hasCookie =
        _resolvedCookieJar?.hasCookiesFor(cookieTarget) ?? false;

    return GestureDetector(
      key: ValueKey('book-source-${source.bookSourceUrl}'),
      onLongPress: () => _enterSelectionWith(source),
      child: ContentPanel(
        backgroundColor: _selecting && selected
            ? colors.primaryContainer.withValues(alpha: 0.25)
            : null,
        onTap: _selecting ? () => _toggleSelection(source) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (_selecting) ...[
                  Icon(
                    selected
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    color: selected ? colors.primary : colors.onSurfaceVariant,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                ],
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
            if (report != null) ...[
              const SizedBox(height: 8),
              AppText(
                report.success
                    ? '最近测试通过 · ${report.chapterCount} 章 (${report.elapsedMs} ms)'
                    : report.needsVerification
                    ? '需要网页验证：${report.error ?? ''}'
                    : '测试失败：${report.error ?? '未知错误'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: report.success ? colors.primary : colors.error,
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
                if (_resolvedCookieJar != null)
                  GlassTextButton(
                    compact: true,
                    selected: hasCookie ? true : null,
                    onPressed: () => _openCookieSheet(source),
                    child: AppText(hasCookie ? 'Cookie ✓' : '验证/Cookie'),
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
      ),
    );
  }
}

class _ImportBookSourceSheet extends StatefulWidget {
  const _ImportBookSourceSheet({
    required this.store,
    required this.rssStore,
    required this.repository,
    required this.onImported,
  });

  final BookSourceStore store;
  final RssSourceStore? rssStore;
  final CustomBookSourceRepository repository;
  final ValueChanged<String> onImported;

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

  Future<void> _importRawJson(String raw) async {
    final kind = detectLegadoJsonKind(raw);
    if (kind == 'rssSource' && widget.rssStore != null) {
      final result = await widget.rssStore!.importJson(raw);
      if (!mounted) return;
      Navigator.pop(context);
      widget.onImported(
        '检测到订阅源格式，已导入到「订阅源」：新增 ${result.added}，更新 ${result.updated}'
        '${result.skipped > 0 ? '，跳过 ${result.skipped}' : ''}',
      );
      return;
    }
    final result = await widget.store.importJson(raw);
    if (!mounted) return;
    Navigator.pop(context);
    widget.onImported(
      '导入完成：新增 ${result.added}，更新 ${result.updated}'
      '${result.skipped > 0 ? '，跳过 ${result.skipped}' : ''}',
    );
  }

  Future<void> _importFromJsonText() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _importRawJson(_jsonController.text);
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
      final msg = await importLegadoLinkOrUrl(
        _urlController.text,
        bookStore: widget.store,
        rssStore: widget.rssStore,
        http: widget.repository.http,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onImported(msg);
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
      await _importRawJson(raw);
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
              '兼容 Legado（开源阅读）标准 JSON 数组、单书源对象及 legado://import/... 分享链接（自动区分书源与订阅源）',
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
              '方式一：网络链接 / legado:// 导入',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _urlController,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: 'https://.../sources.json 或 legado://...',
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
    required this.cookieJar,
    required this.bookStore,
    required this.rssStore,
    required this.onReport,
  });

  final LegadoBookSource source;
  final CustomBookSourceRepository repository;
  final BookSourceCookieJar? cookieJar;
  final BookSourceStore bookStore;
  final RssSourceStore? rssStore;
  final ValueChanged<BookSourceTestReport> onReport;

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
    widget.onReport(result);
    if (mounted) {
      setState(() {
        _running = false;
        _report = result;
      });
    }
  }

  Future<void> _verifyAndRetry() async {
    final jar = widget.cookieJar;
    if (jar == null) return;
    final target =
        _report?.failedUrl ??
        (widget.source.loginUrl?.isNotEmpty == true
            ? widget.source.loginUrl!
            : widget.source.bookSourceUrl);
    final res = await openSourceWebViewAndPersist(
      url: target,
      title: '网页验证 · ${widget.source.bookSourceName}',
      headers: widget.source.parsedHeaders,
      cookieJar: jar,
      bookStore: widget.bookStore,
      rssStore: widget.rssStore,
      http: widget.repository.http,
    );
    if (!mounted) return;
    if (res.session != null) {
      await _runTest();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final report = _report;
    final showVerifyButton =
        report != null &&
        !report.success &&
        widget.cookieJar != null &&
        (report.needsVerification || (report.error?.contains('HTTP 403') ?? false));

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
                    if (report.error != null) ...[
                      AppText(report.error!),
                      if (showVerifyButton) ...[
                        const SizedBox(height: 12),
                        GlassTextButton(
                          compact: true,
                          onPressed: _running ? null : _verifyAndRetry,
                          child: const AppText('打开内置浏览器验证并重试'),
                        ),
                      ],
                    ] else ...[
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
