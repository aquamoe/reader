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
import 'book_source_http.dart';
import 'book_source_model.dart';
import 'book_source_store.dart';
import 'book_source_web_helper.dart';
import 'custom_book_source_repository.dart';
import 'rss_source_model.dart';
import 'rss_source_service.dart';
import 'rss_source_store.dart';

enum _RssFilterMode { all, enabled, disabled }

class RssSourcePage extends StatefulWidget {
  const RssSourcePage({
    super.key,
    required this.rssStore,
    required this.bookStore,
    required this.repository,
    required this.cookieJar,
    this.reduceMotion = false,
  });

  final RssSourceStore rssStore;
  final BookSourceStore bookStore;
  final CustomBookSourceRepository repository;
  final BookSourceCookieJar cookieJar;
  final bool reduceMotion;

  @override
  State<RssSourcePage> createState() => _RssSourcePageState();
}

class _RssSourcePageState extends State<RssSourcePage> {
  final _filterController = TextEditingController();
  String _filter = '';
  _RssFilterMode _statusFilter = _RssFilterMode.all;
  String? _groupFilter;
  bool _selecting = false;
  final Set<String> _selectedKeys = {};

  @override
  void initState() {
    super.initState();
    widget.rssStore.addListener(_changed);
    widget.cookieJar.addListener(_changed);
    _filterController.addListener(() {
      final next = _filterController.text.trim().toLowerCase();
      if (next != _filter) setState(() => _filter = next);
    });
    if (!widget.rssStore.loaded) {
      widget.rssStore.load();
    }
    if (!widget.cookieJar.loaded) {
      widget.cookieJar.load();
    }
  }

  void _changed() {
    if (!mounted) return;
    final validKeys = {
      for (final s in widget.rssStore.sources)
        RssSourceStore.normalizeSourceKey(s.sourceUrl),
    };
    _selectedKeys.removeWhere((k) => !validKeys.contains(k));
    setState(() {});
  }

  @override
  void dispose() {
    widget.rssStore.removeListener(_changed);
    widget.cookieJar.removeListener(_changed);
    _filterController.dispose();
    super.dispose();
  }

  List<LegadoRssSource> get _filteredSources {
    final all = widget.rssStore.sources;
    return all.where((source) {
      if (_statusFilter == _RssFilterMode.enabled && !source.enabled) {
        return false;
      }
      if (_statusFilter == _RssFilterMode.disabled && source.enabled) {
        return false;
      }
      if (_groupFilter != null) {
        final groups = (source.sourceGroup ?? '')
            .split(RegExp(r'[,，;；]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty);
        if (!groups.contains(_groupFilter)) return false;
      }
      if (_filter.isEmpty) return true;
      return source.sourceName.toLowerCase().contains(_filter) ||
          source.sourceUrl.toLowerCase().contains(_filter) ||
          (source.sourceGroup?.toLowerCase().contains(_filter) ?? false);
    }).toList();
  }

  void _toggleSelection(LegadoRssSource source) {
    final key = RssSourceStore.normalizeSourceKey(source.sourceUrl);
    setState(() {
      if (_selectedKeys.contains(key)) {
        _selectedKeys.remove(key);
      } else {
        _selectedKeys.add(key);
      }
    });
  }

  void _enterSelectionWith(LegadoRssSource source) {
    final key = RssSourceStore.normalizeSourceKey(source.sourceUrl);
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

  void _selectAllFiltered(List<LegadoRssSource> filtered) {
    setState(() {
      for (final s in filtered) {
        _selectedKeys.add(RssSourceStore.normalizeSourceKey(s.sourceUrl));
      }
    });
  }

  void _invertSelection(List<LegadoRssSource> filtered) {
    setState(() {
      for (final s in filtered) {
        final key = RssSourceStore.normalizeSourceKey(s.sourceUrl);
        if (_selectedKeys.contains(key)) {
          _selectedKeys.remove(key);
        } else {
          _selectedKeys.add(key);
        }
      }
    });
  }

  Future<void> _batchSetEnabled(bool enabled) async {
    if (_selectedKeys.isEmpty) return;
    await widget.rssStore.setManyEnabled(_selectedKeys, enabled);
    if (mounted) {
      showNovelFeedback(
        context,
        enabled
            ? '已启用 ${_selectedKeys.length} 个订阅源'
            : '已禁用 ${_selectedKeys.length} 个订阅源',
      );
    }
  }

  Future<void> _batchExport() async {
    if (_selectedKeys.isEmpty) return;
    final json = widget.rssStore.exportSelectedJson(_selectedKeys);
    await Clipboard.setData(ClipboardData(text: json));
    if (mounted) {
      showNovelFeedback(context, '已复制 ${_selectedKeys.length} 个订阅源 JSON 到剪贴板');
    }
  }

  Future<void> _batchDelete() async {
    if (_selectedKeys.isEmpty) return;
    final count = _selectedKeys.length;
    final confirmed = await confirmNovelAction(
      context,
      title: '批量删除订阅源',
      message: '确定删除选中的 $count 个订阅源吗？此操作不可撤销。',
      confirmLabel: '删除 $count 项',
      reduceMotion: widget.reduceMotion,
    );
    if (!confirmed) return;
    final removed = await widget.rssStore.removeMany(_selectedKeys);
    if (!mounted) return;
    _exitSelection();
    showNovelFeedback(context, '已批量删除 $removed 个订阅源');
  }

  Future<void> _openImportSheet() async {
    await showJellySheet<void>(
      context: context,
      reduceMotion: widget.reduceMotion,
      maxWidth: 520,
      builder: (_) => _ImportRssSourceSheet(
        rssStore: widget.rssStore,
        bookStore: widget.bookStore,
        http: widget.repository.http,
        onFeedback: (msg) {
          if (mounted) showNovelFeedback(context, msg);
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
                '订阅源批量管理',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              GlassTextButton(
                onPressed: widget.rssStore.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        await widget.rssStore.setAllEnabled(true);
                        if (mounted) showNovelFeedback(context, '已启用全部订阅源');
                      },
                child: const AppText('全部启用'),
              ),
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: widget.rssStore.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        await widget.rssStore.setAllEnabled(false);
                        if (mounted) showNovelFeedback(context, '已禁用全部订阅源');
                      },
                child: const AppText('全部禁用'),
              ),
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: widget.rssStore.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        await Clipboard.setData(
                          ClipboardData(text: widget.rssStore.exportJson()),
                        );
                        if (mounted) {
                          showNovelFeedback(context, '已复制全部订阅源 JSON 到剪贴板');
                        }
                      },
                child: const AppText('复制全部订阅源 JSON'),
              ),
              if (LocalPlatform.fileActions) ...[
                const SizedBox(height: 8),
                GlassTextButton(
                  onPressed: widget.rssStore.sources.isEmpty
                      ? null
                      : () async {
                          Navigator.pop(sheet);
                          try {
                            final saved = await LocalPlatform.exportBackup(
                              widget.rssStore.exportJson(),
                              'legado-rss-sources.json',
                            );
                            if (mounted && saved) {
                              showNovelFeedback(context, '已导出订阅源 JSON 文件');
                            }
                          } catch (_) {
                            if (mounted) {
                              showNovelFeedback(context, '导出订阅源失败，请重试');
                            }
                          }
                        },
                  child: const AppText('导出为 JSON 文件'),
                ),
              ],
              const SizedBox(height: 8),
              GlassTextButton(
                onPressed: widget.rssStore.sources.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(sheet);
                        final confirmed = await confirmNovelAction(
                          context,
                          title: '清空全部订阅源',
                          message: '确定移除当前保存的所有订阅源吗？',
                          confirmLabel: '确认清空',
                          reduceMotion: widget.reduceMotion,
                        );
                        if (!confirmed) return;
                        await widget.rssStore.clearAll();
                        if (mounted) showNovelFeedback(context, '已清空全部订阅源');
                      },
                haptic: HapticCue.warning,
                child: const AppText('清空全部订阅源'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openRssSource(LegadoRssSource source) async {
    if (source.singleUrl) {
      final result = await openSourceWebViewAndPersist(
        url: source.sourceUrl,
        title: source.sourceName,
        headers: source.parsedHeaders,
        cookieJar: widget.cookieJar,
        bookStore: widget.bookStore,
        rssStore: widget.rssStore,
        http: widget.repository.http,
        mode: 'browse',
      );
      if (!mounted) return;
      if (result.importMessage != null) {
        showNovelFeedback(context, result.importMessage!);
      } else if (result.session == null && !LocalPlatform.android) {
        showNovelFeedback(context, '当前平台不支持内置 WebView 浏览');
      }
      return;
    }
    await pushNovelPage<void>(
      context,
      _RssFeedPage(
        source: source,
        rssStore: widget.rssStore,
        bookStore: widget.bookStore,
        http: widget.repository.http,
        cookieJar: widget.cookieJar,
        reduceMotion: widget.reduceMotion,
      ),
      reduceMotion: widget.reduceMotion,
    );
  }

  Future<void> _deleteSingle(LegadoRssSource source) async {
    final confirmed = await confirmNovelAction(
      context,
      title: '删除订阅源',
      message: '确定移除「${source.sourceName}」吗？',
      confirmLabel: '删除',
      reduceMotion: widget.reduceMotion,
    );
    if (!confirmed) return;
    await widget.rssStore.remove(source.sourceUrl);
    if (mounted) showNovelFeedback(context, '已删除「${source.sourceName}」');
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.rssStore.sources;
    final filtered = _filteredSources;
    final groups = widget.rssStore.groups;
    final enabledCount = widget.rssStore.enabledSources.length;

    return ArchiveFeaturePage(
      title: '订阅源',
      code: 'RSS / LEGADO SUBSCRIPTION',
      actions: [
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
          label: '导入订阅源',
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
                hint: '筛选订阅源名称、分组或网址',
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
                            _statusFilter == _RssFilterMode.all &&
                            _groupFilter == null,
                        onPressed: () => setState(() {
                          _statusFilter = _RssFilterMode.all;
                          _groupFilter = null;
                        }),
                        child: AppText('全部 (${all.length})'),
                      ),
                      const SizedBox(width: 8),
                      GlassTextButton(
                        compact: true,
                        selected: _statusFilter == _RssFilterMode.enabled,
                        onPressed: () => setState(
                          () => _statusFilter = _RssFilterMode.enabled,
                        ),
                        child: AppText('已启用 ($enabledCount)'),
                      ),
                      const SizedBox(width: 8),
                      GlassTextButton(
                        compact: true,
                        selected: _statusFilter == _RssFilterMode.disabled,
                        onPressed: () => setState(
                          () => _statusFilter = _RssFilterMode.disabled,
                        ),
                        child: AppText('已禁用 (${all.length - enabledCount})'),
                      ),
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
              if (_selecting) ...[
                _buildBatchToolbar(context, filtered),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    child: AppText(
                      all.isEmpty
                          ? '支持 Legado 订阅源（RSS/Atom、规则抓取、单页浏览与一键导入书源页）'
                          : '共 ${all.length} 个订阅源 · 已启用 $enabledCount 个'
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
                    child: const AppText('导入订阅源'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (all.isEmpty)
                ContentNotice(
                  icon: CupertinoIcons.news,
                  title: '还没有订阅源',
                  message:
                      '支持导入 Legado 标准 RssSource JSON、RSS/Atom 订阅链接或网页源；在单页订阅中点击 legado:// 链接可一键导入书源。',
                  actionLabel: '立即导入',
                  onRetry: _openImportSheet,
                )
              else if (filtered.isEmpty)
                const ContentNotice(
                  icon: CupertinoIcons.search,
                  title: '没有匹配的订阅源',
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
    List<LegadoRssSource> filtered,
  ) {
    final selectedCount = _selectedKeys.length;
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

  Widget _buildSourceCard(BuildContext context, LegadoRssSource source) {
    final colors = Theme.of(context).colorScheme;
    final key = RssSourceStore.normalizeSourceKey(source.sourceUrl);
    final selected = _selectedKeys.contains(key);
    final hasCookie = widget.cookieJar.hasCookiesFor(
      source.loginUrl?.isNotEmpty == true ? source.loginUrl! : source.sourceUrl,
    );

    return GestureDetector(
      key: ValueKey('rss-source-${source.sourceUrl}'),
      onLongPress: () => _enterSelectionWith(source),
      child: ContentPanel(
        backgroundColor: _selecting && selected
            ? colors.primaryContainer.withValues(alpha: 0.25)
            : null,
        onTap: _selecting
            ? () => _toggleSelection(source)
            : () => _openRssSource(source),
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
                              source.sourceName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (source.singleUrl) ...[
                            const SizedBox(width: 8),
                            const BookSourceBadge('网页'),
                          ],
                          if (source.sourceGroup != null &&
                              source.sourceGroup!.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            BookSourceBadge(source.sourceGroup!),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      ArchiveCode(source.sourceUrl),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: source.enabled,
                  onChanged: (value) =>
                      widget.rssStore.setEnabled(source.sourceUrl, value),
                ),
              ],
            ),
            if (source.sourceComment != null &&
                source.sourceComment!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              AppText(
                source.sourceComment!.trim(),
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
                  onPressed: () => _openRssSource(source),
                  child: AppText(source.singleUrl ? '网页浏览' : '打开阅读'),
                ),
                GlassTextButton(
                  compact: true,
                  selected: hasCookie ? true : null,
                  onPressed: () => showSourceCookieSheet(
                    context,
                    sourceName: source.sourceName,
                    targetUrl: source.loginUrl?.isNotEmpty == true
                        ? source.loginUrl!
                        : source.sourceUrl,
                    headers: source.parsedHeaders,
                    cookieJar: widget.cookieJar,
                    bookStore: widget.bookStore,
                    rssStore: widget.rssStore,
                    http: widget.repository.http,
                    reduceMotion: widget.reduceMotion,
                  ),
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
                      showNovelFeedback(context, '已复制订阅源 JSON');
                    }
                  },
                  child: const AppText('复制 JSON'),
                ),
                GlassTextButton(
                  compact: true,
                  haptic: HapticCue.warning,
                  onPressed: () => _deleteSingle(source),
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

class _ImportRssSourceSheet extends StatefulWidget {
  const _ImportRssSourceSheet({
    required this.rssStore,
    required this.bookStore,
    required this.http,
    required this.onFeedback,
  });

  final RssSourceStore rssStore;
  final BookSourceStore bookStore;
  final BookSourceHttp http;
  final ValueChanged<String> onFeedback;

  @override
  State<_ImportRssSourceSheet> createState() => _ImportRssSourceSheetState();
}

class _ImportRssSourceSheetState extends State<_ImportRssSourceSheet> {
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
    if (kind == 'bookSource') {
      final res = await widget.bookStore.importJson(raw);
      if (!mounted) return;
      Navigator.pop(context);
      widget.onFeedback(
        '检测到书源格式，已导入到「书源管理」：新增 ${res.added}，更新 ${res.updated}'
        '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}',
      );
      return;
    }
    final res = await widget.rssStore.importJson(raw);
    if (!mounted) return;
    Navigator.pop(context);
    widget.onFeedback(
      '订阅源导入完成：新增 ${res.added}，更新 ${res.updated}'
      '${res.skipped > 0 ? '，跳过 ${res.skipped}' : ''}',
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
      final message = await importLegadoLinkOrUrl(
        _urlController.text,
        bookStore: widget.bookStore,
        rssStore: widget.rssStore,
        http: widget.http,
        preferRss: true,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onFeedback(message);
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
              '导入订阅源',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            AppText(
              '兼容 Legado 订阅源 JSON（RssSource）、https:// 订阅源合集链接及 legado://import/... 分享链接',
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
                hintText: 'https://.../rssSources.json 或 legado://...',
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
              '方式二：粘贴订阅源 JSON',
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
                hintText: '粘贴 Legado RssSource JSON 内容…',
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
                          _jsonController.text = sampleLegadoRssSourceTemplate;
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

class _RssFeedPage extends StatefulWidget {
  const _RssFeedPage({
    required this.source,
    required this.rssStore,
    required this.bookStore,
    required this.http,
    required this.cookieJar,
    required this.reduceMotion,
  });

  final LegadoRssSource source;
  final RssSourceStore rssStore;
  final BookSourceStore bookStore;
  final BookSourceHttp http;
  final BookSourceCookieJar cookieJar;
  final bool reduceMotion;

  @override
  State<_RssFeedPage> createState() => _RssFeedPageState();
}

class _RssFeedPageState extends State<_RssFeedPage> {
  late final RssSourceService _service = RssSourceService(widget.http);
  late final List<RssSortTab> _tabs = widget.source.sortTabs;
  int _tabIndex = 0;
  bool _loading = true;
  bool _loadingMore = false;
  List<RssArticle> _articles = [];
  String? _nextPageUrl;
  String? _currentUrl;
  String? _error;
  bool _needsVerification = false;
  String? _failedUrl;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  String get _activeTabUrl => _tabs.isNotEmpty
      ? BookSourceHttp.resolveUrl(
          widget.source.sourceUrl,
          _tabs[_tabIndex].url,
        )
      : widget.source.sourceUrl;

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _needsVerification = false;
      _failedUrl = null;
    });
    try {
      final result = await _service.fetchArticles(
        widget.source,
        url: _activeTabUrl,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _articles = result.articles;
        _nextPageUrl = result.nextPageUrl;
        _currentUrl = result.currentUrl;
      });
    } on BookSourceVerificationRequiredException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
        _needsVerification = true;
        _failedUrl = error.url;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is FormatException ? error.message : error.toString();
      });
    }
  }

  Future<void> _loadMore() async {
    final next = _nextPageUrl;
    if (next == null || next.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await _service.fetchArticles(widget.source, url: next);
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _articles = [..._articles, ...result.articles];
        _nextPageUrl = result.nextPageUrl;
        _currentUrl = result.currentUrl;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _loadingMore = false);
        showNovelFeedback(
          context,
          error is FormatException ? error.message : '加载下一页失败',
        );
      }
    }
  }

  Future<void> _openInBrowser({String? url, String mode = 'browse'}) async {
    final target = url ?? _currentUrl ?? _activeTabUrl;
    final res = await openSourceWebViewAndPersist(
      url: target,
      title: widget.source.sourceName,
      headers: widget.source.parsedHeaders,
      cookieJar: widget.cookieJar,
      bookStore: widget.bookStore,
      rssStore: widget.rssStore,
      http: widget.http,
      mode: mode,
    );
    if (!mounted) return;
    if (res.importMessage != null) {
      showNovelFeedback(context, res.importMessage!);
    }
    if (res.session != null && mode == 'verify') {
      await _loadInitial();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ArchiveFeaturePage(
      title: widget.source.sourceName,
      code: 'RSS FEED',
      actions: [
        GlassIconButton(
          icon: CupertinoIcons.globe,
          label: '网页打开',
          onPressed: () => _openInBrowser(mode: 'browse'),
        ),
        const SizedBox(width: 8),
        GlassIconButton(
          icon: CupertinoIcons.refresh,
          label: '刷新',
          onPressed: _loadInitial,
        ),
      ],
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: featurePadding(context),
            children: [
              if (_tabs.length > 1) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < _tabs.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        GlassTextButton(
                          compact: true,
                          selected: i == _tabIndex,
                          onPressed: () {
                            if (_tabIndex == i) return;
                            setState(() => _tabIndex = i);
                            _loadInitial();
                          },
                          child: AppText(_tabs[i].name),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else if (_error != null)
                ContentNotice(
                  icon: _needsVerification
                      ? CupertinoIcons.shield
                      : CupertinoIcons.exclamationmark_triangle,
                  title: _needsVerification ? '需要完成网页验证' : '订阅内容加载失败',
                  message: _error,
                  actionLabel: _needsVerification ? '网页验证并重试' : '重试',
                  onRetry: _needsVerification
                      ? () => _openInBrowser(
                          url: _failedUrl ??
                              (widget.source.loginUrl?.isNotEmpty == true
                                  ? widget.source.loginUrl!
                                  : _activeTabUrl),
                          mode: 'verify',
                        )
                      : _loadInitial,
                  secondaryAction: _needsVerification
                      ? null
                      : GlassTextButton(
                          compact: true,
                          onPressed: () => _openInBrowser(mode: 'browse'),
                          child: const AppText('用内置浏览器打开'),
                        ),
                )
              else if (_articles.isEmpty)
                ContentNotice(
                  icon: CupertinoIcons.doc_text,
                  title: '暂无解析到文章条目',
                  message: '若该站点为网页合集或需要 JS 渲染，可点击下方在内置浏览器中打开（支持直接点击 legado:// 导入书源）。',
                  actionLabel: '在内置浏览器打开',
                  onRetry: () => _openInBrowser(mode: 'browse'),
                )
              else ...[
                for (final article in _articles) ...[
                  ContentPanel(
                    onTap: () => pushNovelPage<void>(
                      context,
                      _RssArticlePage(
                        source: widget.source,
                        article: article,
                        service: _service,
                        rssStore: widget.rssStore,
                        bookStore: widget.bookStore,
                        cookieJar: widget.cookieJar,
                        reduceMotion: widget.reduceMotion,
                      ),
                      reduceMotion: widget.reduceMotion,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          article.title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                        if (article.pubDate != null &&
                            article.pubDate!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          ArchiveCode(article.pubDate!),
                        ],
                        if (article.description != null &&
                            article.description!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          AppText(
                            article.description!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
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
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_nextPageUrl != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      child: GlassTextButton(
                        onPressed: _loadingMore ? null : _loadMore,
                        child: AppText(_loadingMore ? '正在加载…' : '加载下一页'),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RssArticlePage extends StatefulWidget {
  const _RssArticlePage({
    required this.source,
    required this.article,
    required this.service,
    required this.rssStore,
    required this.bookStore,
    required this.cookieJar,
    required this.reduceMotion,
  });

  final LegadoRssSource source;
  final RssArticle article;
  final RssSourceService service;
  final RssSourceStore rssStore;
  final BookSourceStore bookStore;
  final BookSourceCookieJar cookieJar;
  final bool reduceMotion;

  @override
  State<_RssArticlePage> createState() => _RssArticlePageState();
}

class _RssArticlePageState extends State<_RssArticlePage> {
  bool _loading = true;
  String _body = '';
  String? _error;
  bool _needsVerification = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _needsVerification = false;
    });
    try {
      final text = await widget.service.fetchArticleContent(
        widget.source,
        widget.article,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _body = text;
      });
    } on BookSourceVerificationRequiredException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
        _needsVerification = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is FormatException ? error.message : error.toString();
      });
    }
  }

  Future<void> _openWeb({String mode = 'browse'}) async {
    final res = await openSourceWebViewAndPersist(
      url: widget.article.link,
      title: widget.article.title,
      headers: widget.source.parsedHeaders,
      cookieJar: widget.cookieJar,
      bookStore: widget.bookStore,
      rssStore: widget.rssStore,
      http: widget.service.http,
      mode: mode,
    );
    if (!mounted) return;
    if (res.importMessage != null) {
      showNovelFeedback(context, res.importMessage!);
    }
    if (res.session != null && mode == 'verify') {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ArchiveFeaturePage(
      title: widget.article.title,
      code: widget.source.sourceName,
      actions: [
        GlassIconButton(
          icon: CupertinoIcons.globe,
          label: '原网页打开',
          onPressed: () => _openWeb(mode: 'browse'),
        ),
      ],
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: featurePadding(context),
            children: [
              AppText(
                widget.article.title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              if (widget.article.pubDate != null &&
                  widget.article.pubDate!.isNotEmpty) ...[
                const SizedBox(height: 6),
                ArchiveCode(widget.article.pubDate!),
              ],
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else if (_error != null)
                ContentNotice(
                  icon: CupertinoIcons.exclamationmark_triangle,
                  title: _needsVerification ? '需要网页验证' : '正文加载失败',
                  message: _error,
                  actionLabel: _needsVerification ? '网页验证并重试' : '原网页查看',
                  onRetry: _needsVerification
                      ? () => _openWeb(mode: 'verify')
                      : () => _openWeb(mode: 'browse'),
                )
              else if (_body.isEmpty)
                ContentNotice(
                  icon: CupertinoIcons.globe,
                  title: '该条目未包含纯文本正文',
                  message: '请点击下方直接在内置浏览器中查看原网页。',
                  actionLabel: '在内置浏览器查看',
                  onRetry: () => _openWeb(mode: 'browse'),
                )
              else
                ContentPanel(
                  child: SelectableText(
                    _body,
                    style: const TextStyle(fontSize: 15, height: 1.75),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
