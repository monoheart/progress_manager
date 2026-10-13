import 'package:flutter/material.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
      // 组内按 sortKey 降序：新建/状态变更置顶，拖动后保持手动顺序；
      // 编辑与 ±1 不碰 sortKey，所以顺序永远不跳。
      ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
  }

  Future<void> _openEditor({WorkItem? existing}) async {
    // 编辑前留一份快照，用于生成差异日志。
    final before = existing == null
        ? null
        : (title: existing.title,
            current: existing.current,
            total: existing.total,
            status: existing.status);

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

    setState(() {
      final index = _items.indexWhere((e) => e.id == result.id);
      if (index >= 0) {
        _items[index] = result;
      } else {
        _items.add(result);
      }
    });

    // 状态变更 → 跳到新分组顶部；其它改动不动顺序。
    if (before != null && before.status != result.status) {
      result.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
    }

    if (before == null) {
      // 状态非默认时记下来，导入时才能还原创建时的状态。
      final statusNote =
          result.status == WorkStatus.inProgress ? '' : '（状态 ${result.status.label}）';
      _log('创建了《${result.title}》${result.progressText}$statusNote');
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
      ];
      if (changes.isEmpty) {
        _log('查看了《${result.title}》（无改动）');
      } else {
        _log('编辑了《${result.title}》：${changes.join('，')}');
      }
    }
    await _persist();
  }

  void _bump(WorkItem item, double delta) {
    final before = item.current;
    var next = item.current + delta;
    if (next < 0) next = 0;
    if (item.total > 0 && next > item.total) next = item.total;
    if (next == before) return;

    var statusNote = '';
    setState(() {
      item.current = next;
      item.updatedAt = DateTime.now();
      if (item.total > 0 && next >= item.total) {
        if (item.status != WorkStatus.finished) {
          item.status = WorkStatus.finished;
          item.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
          statusNote = '，状态变为已完成';
        }
      } else if (item.status == WorkStatus.finished) {
        item.status = WorkStatus.inProgress;
        item.sortKey = DateTime.now().millisecondsSinceEpoch.toDouble();
        statusNote = '，状态变为进行中';
      }
    });
    _log('在《${item.title}》上标记了进度 ${item.progressText}$statusNote');
    _persist();
  }

  /// 长按拖动后的回调：移动条目、重写本组 sortKey、记日志、落盘。
  void _reorder(int oldIndex, int newIndex) {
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
                  onChanged: (v) => setState(() => _query = v),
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
                        child: _WorkCard(item: item),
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
        onSelected: (_) => setState(() => _filter = status),
      ),
    );
  }
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({required this.item});

  final WorkItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = item.fraction;
    final finished = item.status == WorkStatus.finished;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context
            .findAncestorStateOfType<_HomePageState>()
            ?._openEditor(existing: item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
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
                            decoration:
                                finished ? TextDecoration.lineThrough : null,
                          ),
                    ),
                  ),
                  _StatusTag(status: item.status),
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
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: fraction ?? 0,
                            minHeight: 6,
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: '-1',
                    icon: const Icon(Icons.remove),
                    onPressed: item.current <= 0
                        ? null
                        : () => context
                            .findAncestorStateOfType<_HomePageState>()
                            ?._bump(item, -1),
                  ),
                  IconButton.filledTonal(
                    tooltip: '+1',
                    icon: const Icon(Icons.add),
                    onPressed: () => context
                        .findAncestorStateOfType<_HomePageState>()
                        ?._bump(item, 1),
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

class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.status});

  final WorkStatus status;

  @override
  Widget build(BuildContext context) {
    final (color, bg) = switch (status) {
      WorkStatus.inProgress => (Colors.teal.shade700, Colors.teal.shade50),
      WorkStatus.paused => (Colors.orange.shade800, Colors.orange.shade50),
      WorkStatus.finished => (Colors.green.shade800, Colors.green.shade50),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: TextStyle(fontSize: 12, color: color),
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
