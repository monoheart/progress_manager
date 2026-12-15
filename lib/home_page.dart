import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'completion_effect.dart';
import 'edit_page.dart';
import 'log_page.dart';
import 'log_store.dart';
import 'models/work_item.dart';
import 'order.dart';
import 'storage.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _storage = Storage();
  final _logs = LogStore();
  final _searchController = TextEditingController();

  List<WorkItem> _items = [];

  /// 当前筛选：每次启动默认显示"进行中"。
  WorkStatus _filter = WorkStatus.inProgress;
  String _query = '';
  bool _loaded = false;

  /// "+1" 就地二级确认：记录当前已点过一次的条目 id 与自动取消计时器。
  static const _armDuration = Duration(milliseconds: 3500);
  String? _armedId;
  Timer? _armTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _armTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _clearArmed() {
    _armTimer?.cancel();
    _armTimer = null;
    if (_armedId != null) {
      setState(() => _armedId = null);
    }
  }

  Future<void> _load() async {
    final items = await _storage.load();
    await _logs.load();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loaded = true;
    });
  }

  Future<void> _persist() => _storage.save(_items);

  /// 记日志（失败不影响主流程）。
  void _log(String message) {
    _logs.append(message).catchError((_) {});
  }

  List<WorkItem> get _visible {
    final query = _query.trim().toLowerCase();
    return _items.where((item) {
      if (item.status != _filter) return false;
      if (query.isEmpty) return true;
      return item.title.toLowerCase().contains(query);
    }).toList()
      // 置顶的永远在前，同区内按 sortKey 降序。
      ..sort(compareWorkItems);
  }

  Future<void> _openEditor({WorkItem? existing}) async {
    _clearArmed();
    // 编辑前留一份快照，用于生成差异日志。
    final before = existing == null
        ? null
        : (
            title: existing.title,
            current: existing.current,
            total: existing.total,
            status: existing.status,
            pinned: existing.pinned,
          );

    final outcome = await showDialog<({WorkItem item, bool delete})>(
      context: context,
      builder: (_) => EditPage(item: existing),
    );
    if (outcome == null) return;

    // 在编辑对话框里点了"删除"：复用主页的确认 + 删除 + 日志流程。
    if (outcome.delete) {
      await _delete(outcome.item);
      return;
    }
    final result = outcome.item;
    if (result.status != WorkStatus.inProgress) {
      result.pinned = false;
    }

    setState(() {
      final index = _items.indexWhere((e) => e.id == result.id);
      if (index >= 0) {
        _items[index] = result;
      } else {
        _items.add(result);
      }
      // 状态变更或新置顶 → 跳到所在区域顶部；其它改动不动顺序。
      if (before != null &&
          (before.status != result.status ||
              (!before.pinned && result.pinned))) {
        result.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
      }
    });

    if (before == null) {
      // 状态非默认时记下来，导入时才能还原创建时的状态。
      final statusNote =
          result.status == WorkStatus.inProgress ? '' : '（状态 ${result.status.label}）';
      _log('创建了《${result.title}》${result.progressText}$statusNote');
      if (result.pinned) {
        _log('置顶了《${result.title}》');
      }
    } else {
      final changes = <String>[
        if (before.title != result.title)
          '标题「${before.title}」→「${result.title}」',
        if (before.current != result.current)
          '当前 ${WorkItem.fmt(before.current)} → ${WorkItem.fmt(result.current)}',
        if (before.total != result.total)
          '总共 ${WorkItem.fmt(before.total)} → ${WorkItem.fmt(result.total)}',
        if (before.status != result.status)
          '状态 ${before.status.label} → ${result.status.label}',
        if (before.pinned != result.pinned)
          result.pinned ? '置顶' : '取消置顶',
      ];
      if (changes.isEmpty) {
        _log('查看了《${result.title}》（无改动）');
      } else {
        _log('编辑了《${result.title}》：${changes.join('，')}');
      }
    }
    await _persist();

    final justFinished = result.status == WorkStatus.finished &&
        (before == null || before.status != WorkStatus.finished);
    if (justFinished && mounted) {
      showCompletionEffect(
        context,
        title: result.title,
        progressText: result.progressText,
      );
    }
  }

  void _onTapAdd(WorkItem item) {
    if (item.total > 0 && item.current >= item.total) return;
    if (_armedId == item.id) {
      _armTimer?.cancel();
      _armTimer = null;
      setState(() => _armedId = null);
      HapticFeedback.mediumImpact();
      _bump(item, 1);
      return;
    }

    _armTimer?.cancel();
    HapticFeedback.selectionClick();
    setState(() => _armedId = item.id);
    _armTimer = Timer(_armDuration, () {
      if (mounted && _armedId == item.id) {
        setState(() => _armedId = null);
      }
    });
  }

  void _togglePin(WorkItem item) {
    if (item.status != WorkStatus.inProgress) return;
    _clearArmed();
    final nextPinned = !item.pinned;
    HapticFeedback.selectionClick();
    setState(() {
      item.pinned = nextPinned;
      item.updatedAt = DateTime.now();
      if (nextPinned) {
        item.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
      }
    });
    _log(nextPinned ? '置顶了《${item.title}》' : '取消置顶了《${item.title}》');
    _persist();
  }

  void _bump(WorkItem item, double delta) {
    final before = item.current;
    var next = item.current + delta;
    if (next < 0) next = 0;
    if (item.total > 0 && next > item.total) next = item.total;
    if (next == before) return;

    var statusNote = '';
    var justFinished = false;
    setState(() {
      item.current = next;
      item.updatedAt = DateTime.now();
      if (item.total > 0 && next >= item.total) {
        if (item.status != WorkStatus.finished) {
          item.status = WorkStatus.finished;
          item.pinned = false;
          item.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
          statusNote = '，状态变为已完成';
          justFinished = true;
        }
      } else if (item.status == WorkStatus.finished) {
        item.status = WorkStatus.inProgress;
        item.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
        statusNote = '，状态变为进行中';
      }
    });
    _log('在《${item.title}》上标记了进度 ${item.progressText}$statusNote');
    _persist();

    if (justFinished && mounted) {
      showCompletionEffect(
        context,
        title: item.title,
        progressText: item.progressText,
      );
    }
  }

  /// 长按拖动后的回调：移动条目、重写本组 sortKey、记日志、落盘。
  void _reorder(int oldIndex, int newIndex) {
    _clearArmed();
    // 搜索时拖动已禁用，这里拿到的一定是整个状态分组。
    final visible = _visible;
    final item = applyReorder(visible, oldIndex, newIndex, DateTime.now());
    if (item == null) return; // 原地放下或下标异常：什么都不改。
    setState(() {});
    final position = visible.indexOf(item) + 1;
    _log('调整了《${item.title}》的顺序：第 $position 位（状态 ${item.status.label}）');
    _persist();
  }

  Future<void> _delete(WorkItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除记录'),
        content: Text('确定删除《${item.title}》吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _items.removeWhere((e) => e.id == item.id));
    _log('删除了《${item.title}》（当时 ${item.progressText}）');
    await _persist();
  }

  Future<void> _openLogPage() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LogPage(
          store: _logs,
          currentCount: _items.length,
          onImported: _applyImport,
        ),
      ),
    );
  }

  /// 用日志文件导入的作品整体替换当前数据（导入前已在日志页确认过覆盖）。
  void _applyImport(List<WorkItem> items, String source) {
    final oldCount = _items.length;
    setState(() => _items = items);
    _log('从 $source 导入了 ${items.length} 个作品（覆盖了原有 $oldCount 条记录）');
    _persist();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(
        title: const Text('作品进度'),
        actions: [
          // 隐藏入口：菜单里的"日志"。
          PopupMenuButton<String>(
            tooltip: '更多',
            onSelected: (value) {
              if (value == 'log') _openLogPage();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'log', child: Text('日志')),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(108),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: '搜索标题',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                  onChanged: (v) {
                    _clearArmed();
                    setState(() => _query = v);
                  },
                  // 点到别处就取消选中状态（收起光标和键盘）。
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final s in WorkStatus.values)
                      _filterChip(s, s.label),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('添加作品'),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : visible.isEmpty
              ? _EmptyState(
                  message: _items.isEmpty
                      ? '还没有记录，点右下角添加'
                      : (_filter != WorkStatus.inProgress || _query.isNotEmpty)
                          ? '没有匹配的作品'
                          : '当前没有进行中的作品',
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                  itemCount: visible.length,
                  onReorder: _reorder,
                  // 拖动手势由我们自己包，才能在搜索时禁用。
                  buildDefaultDragHandles: false,
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    // 长按卡片拖动；搜索时禁用（结果是子集，写回会打乱整组）。
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey(item.id),
                      index: index,
                      enabled: _query.trim().isEmpty,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _WorkCard(
                          item: item,
                          armed: _armedId == item.id,
                          onTap: () => _openEditor(existing: item),
                          onTogglePin: item.status == WorkStatus.inProgress
                              ? () => _togglePin(item)
                              : null,
                          onTapAdd: (item.total > 0 && item.current >= item.total)
                              ? null
                              : () => _onTapAdd(item),
                        ),
                      ),
                    );
                  },
                ),
    );
  }

  Widget _filterChip(WorkStatus status, String label) {
    final selected = _filter == status;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) {
          _clearArmed();
          setState(() => _filter = status);
        },
      ),
    );
  }
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({
    required this.item,
    required this.armed,
    required this.onTap,
    required this.onTogglePin,
    required this.onTapAdd,
  });

  final WorkItem item;
  final bool armed;
  final VoidCallback onTap;
  final VoidCallback? onTogglePin;
  final VoidCallback? onTapAdd;

  // 置顶卡片配色（克制暖杏金，与普通白底卡片清晰区分且不刺眼）。
  static const _pinCardBg = Color(0xFFFAF1E2);
  static const _pinBorder = Color(0xFFE4C89B);
  static const _pinTitle = Color(0xFF2A2116);
  static const _pinSub = Color(0xFF6A5842);
  static const _pinIcon = Color(0xFFB0731E);
  static const _pinProgress = Color(0xFFC6862A);
  static const _pinTrack = Color(0xFFEAD8BC);
  static const _pinTonalBg = Color(0xFFEDD9BA);
  static const _pinTonalFg = Color(0xFF5C3B0B);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = item.fraction;
    final finished = item.status == WorkStatus.finished;
    final isPinned = item.status == WorkStatus.inProgress && item.pinned;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: isPinned ? _pinCardBg : null,
      elevation: isPinned ? 1 : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isPinned
            ? const BorderSide(color: _pinBorder, width: 1)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isPinned ? _pinTitle : null,
                            decoration:
                                finished ? TextDecoration.lineThrough : null,
                          ),
                    ),
                  ),
                  if (onTogglePin != null)
                    IconButton(
                      tooltip: isPinned ? '取消置顶' : '置顶',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: Icon(
                        isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                        size: 19,
                        color: isPinned ? _pinIcon : scheme.outline,
                      ),
                      onPressed: onTogglePin,
                    ),
                  const SizedBox(width: 2),
                  _StatusTag(status: item.status, pinned: isPinned),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.progressText,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: isPinned ? _pinSub : null,
                              ),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: fraction ?? 0,
                            minHeight: 6,
                            color: isPinned ? _pinProgress : null,
                            backgroundColor: isPinned
                                ? _pinTrack
                                : scheme.surfaceContainerHighest,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _ConfirmAddButton(
                    armed: armed,
                    accentColor: isPinned ? _pinIcon : scheme.primary,
                    tonalBg: isPinned ? _pinTonalBg : scheme.secondaryContainer,
                    tonalFg:
                        isPinned ? _pinTonalFg : scheme.onSecondaryContainer,
                    onPressed: onTapAdd,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "+1" 就地二次点击确认按钮（固定宽高，避免挤压左侧进度条）：
/// 第一次点击变为实心高亮的「✓」，几秒内再点一次才生效。
class _ConfirmAddButton extends StatelessWidget {
  const _ConfirmAddButton({
    required this.armed,
    required this.accentColor,
    required this.tonalBg,
    required this.tonalFg,
    required this.onPressed,
  });

  final bool armed;
  final Color accentColor;
  final Color tonalBg;
  final Color tonalFg;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final scheme = Theme.of(context).colorScheme;

    final bgColor = !enabled
        ? scheme.onSurface.withValues(alpha: 0.08)
        : (armed ? accentColor : tonalBg);
    final fgColor = !enabled
        ? scheme.onSurface.withValues(alpha: 0.32)
        : (armed ? Colors.white : tonalFg);

    return Tooltip(
      message: !enabled
          ? '已完成'
          : (armed ? '再次点击确认 +1' : '+1（需二次确认）'),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(20),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 140),
              child: Icon(
                armed ? Icons.check_rounded : Icons.add,
                key: ValueKey(armed),
                size: 20,
                color: fgColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.status, this.pinned = false});

  final WorkStatus status;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final (color, bg, label) = pinned
        ? (Colors.white, const Color(0xFFC6862A), '置顶')
        : switch (status) {
            WorkStatus.inProgress => (
                Colors.teal.shade700,
                Colors.teal.shade50,
                status.label,
              ),
            WorkStatus.paused => (
                Colors.orange.shade800,
                Colors.orange.shade50,
                status.label,
              ),
            WorkStatus.finished => (
                Colors.green.shade800,
                Colors.green.shade50,
                status.label,
              ),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: pinned ? FontWeight.w600 : FontWeight.normal,
          color: color,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inbox_outlined,
              size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            message,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}
