import 'models/work_item.dart';
import 'order.dart';

/// 数字：整数或小数（与 WorkItem.fmt 的输出对应）。
const _numRe = r'(\d*\.?\d+)';

/// 从导出的日志文本行重建作品列表（"通过日志导入"）。
///
/// 按时间顺序回放日志：创建/编辑/进度/删除，
/// 得到的列表即导入后的完整数据。识别不了的行直接跳过。
List<WorkItem> importFromLogLines(Iterable<String> lines) {
  final items = <WorkItem>[];

  final lineRe = RegExp(r'^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\s+(.+)$');
  final createRe = RegExp('^创建了《(.+?)》$_numRe'
      r'(?: / (\d*\.?\d+))?(?:（状态 (.+?)）)?$');
  final bumpRe = RegExp('^在《(.+?)》上标记了进度 $_numRe'
      r'(?: / (\d*\.?\d+))?(?:，状态变为(.+?))?$');
  final deleteRe = RegExp(r'^删除了《(.+?)》（当时 [^）]*）$');
  final editRe = RegExp(r'^编辑了《(.+?)》：(.*)$');
  final moveRe = RegExp(r'^调整了《(.+?)》的顺序：第 (\d+) 位（状态 (.+?)）$');
  final pinRe = RegExp(r'^置顶了《(.+?)》$');
  final unpinRe = RegExp(r'^取消置顶了《(.+?)》$');

  for (final raw in lines) {
    final line = lineRe.firstMatch(raw.trim());
    if (line == null) continue; // 标题行等无时间戳的内容。
    // DateTime.parse 接受空格分隔，这里统一换回 T 更稳妥。
    final time = DateTime.tryParse(line.group(1)!.replaceFirst(' ', 'T'));
    if (time == null) continue;
    final message = line.group(2)!;

    final create = createRe.firstMatch(message);
    if (create != null) {
      items.add(WorkItem(
        title: create.group(1)!,
        current: _num(create.group(2)),
        total: _num(create.group(3)),
        status: _status(create.group(4)) ?? WorkStatus.inProgress,
        createdAt: time,
        updatedAt: time,
      ));
      continue;
    }

    final bump = bumpRe.firstMatch(message);
    if (bump != null) {
      final item = _findByTitle(items, bump.group(1)!);
      if (item == null) continue;
      final current = _num(bump.group(2));
      item.current = current;
      item.total = _num(bump.group(3), item.total);
      item.updatedAt = time;
      final note = _status(bump.group(4));
      if (note != null) {
        item.status = note;
        if (note != WorkStatus.inProgress) item.pinned = false;
        // 状态变了 → 跳到新分组顶部（与首页 _bump 行为一致）。
        item.sortKey = time.millisecondsSinceEpoch.toDouble();
      } else if (item.total > 0 && current >= item.total) {
        item.status = WorkStatus.finished;
        item.pinned = false;
        item.sortKey = time.millisecondsSinceEpoch.toDouble();
      }
      continue;
    }

    final delete = deleteRe.firstMatch(message);
    if (delete != null) {
      final item = _findByTitle(items, delete.group(1)!);
      if (item != null) items.remove(item);
      continue;
    }

    final edit = editRe.firstMatch(message);
    if (edit != null) {
      _applyEdit(items, edit.group(1)!, edit.group(2)!, time);
      continue;
    }

    final move = moveRe.firstMatch(message);
    if (move != null) {
      final item = _findByTitle(items, move.group(1)!);
      if (item != null) {
        _applyMove(items, item, int.parse(move.group(2)!), time);
      }
      continue;
    }

    final pin = pinRe.firstMatch(message);
    if (pin != null) {
      final item = _findByTitle(items, pin.group(1)!);
      if (item != null && item.status == WorkStatus.inProgress) {
        item.pinned = true;
        item.updatedAt = time;
        item.sortKey = time.millisecondsSinceEpoch.toDouble();
      }
      continue;
    }

    final unpin = unpinRe.firstMatch(message);
    if (unpin != null) {
      final item = _findByTitle(items, unpin.group(1)!);
      if (item != null) {
        item.pinned = false;
        item.updatedAt = time;
      }
      continue;
    }

    // "查看了……（无改动）"等无需处理的行。
  }

  return items;
}

void _applyEdit(
    List<WorkItem> items, String lineTitle, String changes, DateTime time) {
  // 先处理改名：日志里的标题是改名后的，要用旧标题找到这条记录。
  final rename = RegExp(r'标题「(.*?)」→「(.*?)」').firstMatch(changes);
  WorkItem? item;
  var rest = changes;
  if (rename != null) {
    item = _findByTitle(items, rename.group(1)!);
    if (item != null) {
      item.title = rename.group(2)!;
      rest = rest.replaceFirst(rename.group(0)!, '');
    }
  } else {
    item = _findByTitle(items, lineTitle);
  }
  if (item == null) return;

  final current = RegExp('当前 $_numRe → $_numRe').firstMatch(rest);
  if (current != null) item.current = _num(current.group(2));

  final total = RegExp('总共 $_numRe → $_numRe').firstMatch(rest);
  if (total != null) {
    item.total = _num(total.group(2));
    if (item.total > 0 && item.current > item.total) item.current = item.total;
  }

  final status = RegExp(r'状态 (.+?) → ([^，]+)').firstMatch(rest);
  if (status != null) {
    final next = _status(status.group(2));
    if (next != null && next != item.status) {
      item.status = next;
      if (next != WorkStatus.inProgress) item.pinned = false;
      // 状态变更 → 跳到新分组顶部（与首页编辑保存的行为一致）。
      item.sortKey = time.millisecondsSinceEpoch.toDouble();
    }
  }

  final segments = rest.split('，').map((s) => s.trim()).toList();
  if (segments.contains('取消置顶')) {
    item.pinned = false;
  } else if (segments.contains('置顶') && item.status == WorkStatus.inProgress) {
    item.pinned = true;
  }

  item.updatedAt = time;
}

WorkItem? _findByTitle(List<WorkItem> items, String title) {
  for (var i = items.length - 1; i >= 0; i--) {
    if (items[i].title == title) return items[i];
  }
  return null;
}

/// 回放一次手动拖动：把 [item] 移到其状态分组的第 [position] 位（从 1 数），
/// 再按新顺序重写整组 sortKey —— 与首页 applyReorder 的落盘结果一致。
void _applyMove(
    List<WorkItem> items, WorkItem item, int position, DateTime time) {
  final group = items.where((e) => e.status == item.status).toList()
    ..sort(compareWorkItems);
  var target = position - 1;
  if (target < 0) target = 0;
  if (target >= group.length) target = group.length - 1;
  final pinnedCount = group.where((e) => e.pinned).length;
  if (pinnedCount > 0 && pinnedCount < group.length) {
    if (item.pinned) {
      if (target >= pinnedCount) target = pinnedCount - 1;
    } else {
      if (target < pinnedCount) target = pinnedCount;
    }
  }
  group.remove(item);
  group.insert(target, item);
  writeSortKeys(group, time);
}

double _num(String? s, [double or = 0]) => double.tryParse(s ?? '') ?? or;

WorkStatus? _status(String? label) {
  if (label == null) return null;
  for (final s in WorkStatus.values) {
    if (s.label == label) return s;
  }
  return null;
}
