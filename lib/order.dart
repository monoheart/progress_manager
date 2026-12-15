// 拖动排序的落盘逻辑：把"可见顺序"写回 WorkItem.sortKey。
//
// sortKey 只在同一状态分组内比较，所以这里处理的永远是
// 一个状态分组的完整列表（从上到下）。

import 'models/work_item.dart';

/// 组内排序比较器：置顶的永远在前，同为置顶或同为普通时按 sortKey 降序。
int compareWorkItems(WorkItem a, WorkItem b) {
  if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
  return b.sortKey.compareTo(a.sortKey);
}

/// 把 [group] 当前的列表顺序写进 sortKey：越靠前数值越大。
///
/// 以 [now] 的毫秒值为基准逐个减 1，保证严格递减，
/// 且新值一定大于组里所有历史值（历史值都来自更早的时刻）。
void writeSortKeys(List<WorkItem> group, DateTime now) {
  final base = now.millisecondsSinceEpoch.toDouble();
  for (var i = 0; i < group.length; i++) {
    group[i].sortKey = base - i;
  }
}

/// [ReorderableListView.onReorder] 的标准处理：
/// 把 [visible] 中 [oldIndex] 的条目移动到 [newIndex]，随后整组重写 sortKey。
///
/// 若列表同时存在置顶与普通条目，拖动目标会限制在各自区间内（不会跨区改变置顶状态）。
/// 返回被移动的条目供调用方记日志；
/// 下标非法或"原地放下"时返回 null（什么都不改，也不该记日志）。
WorkItem? applyReorder(
    List<WorkItem> visible, int oldIndex, int newIndex, DateTime now) {
  if (oldIndex < 0 || oldIndex >= visible.length) return null;
  // Flutter 惯例：newIndex 是"先移除再插入"之后的下标，往下挪时要先减 1。
  var target = newIndex > oldIndex ? newIndex - 1 : newIndex;
  if (target < 0 || target >= visible.length) return null;

  final dragged = visible[oldIndex];
  final pinnedCount = visible.where((e) => e.pinned).length;
  if (pinnedCount > 0 && pinnedCount < visible.length) {
    if (dragged.pinned) {
      if (target >= pinnedCount) target = pinnedCount - 1;
    } else {
      if (target < pinnedCount) target = pinnedCount;
    }
  }
  if (target == oldIndex) return null;

  final item = visible.removeAt(oldIndex);
  visible.insert(target, item);
  writeSortKeys(visible, now);
  return item;
}
