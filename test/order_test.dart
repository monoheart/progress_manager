import 'package:flutter_test/flutter_test.dart';
import 'package:progress_manager/models/work_item.dart';
import 'package:progress_manager/order.dart';

void main() {
  group('applyReorder（长按拖动的落盘）', () {
    final now = DateTime(2026, 10, 2, 12, 0, 0);

    List<WorkItem> makeList() => [
          WorkItem(title: 'A', sortKey: 300),
          WorkItem(title: 'B', sortKey: 200),
          WorkItem(title: 'C', sortKey: 100),
        ];

    List<String> titles(List<WorkItem> list) =>
        [for (final e in list) e.title];

    bool strictlyDesc(List<WorkItem> list) {
      for (var i = 0; i + 1 < list.length; i++) {
        if (list[i].sortKey <= list[i + 1].sortKey) return false;
      }
      return true;
    }

    test('往下挪：newIndex 先减 1（Flutter 惯例），只挪一格', () {
      final list = makeList();
      final moved = applyReorder(list, 0, 2, now);
      expect(moved!.title, 'A');
      expect(titles(list), ['B', 'A', 'C']);
      expect(strictlyDesc(list), isTrue);
    });

    test('往上挪', () {
      final list = makeList();
      final moved = applyReorder(list, 2, 0, now);
      expect(moved!.title, 'C');
      expect(titles(list), ['C', 'A', 'B']);
      expect(strictlyDesc(list), isTrue);
    });

    test('拖到末尾（newIndex = itemCount）', () {
      final list = makeList();
      final moved = applyReorder(list, 0, 3, now);
      expect(moved!.title, 'A');
      expect(titles(list), ['B', 'C', 'A']);
      expect(strictlyDesc(list), isTrue);
    });

    test('原地放下返回 null，不改顺序也不重写 sortKey', () {
      final list = makeList();
      expect(applyReorder(list, 1, 1, now), isNull);
      expect(titles(list), ['A', 'B', 'C']);
      expect(list.map((e) => e.sortKey), [300.0, 200.0, 100.0]);
    });

    test('下标越界返回 null', () {
      final list = makeList();
      expect(applyReorder(list, 5, 0, now), isNull);
      expect(applyReorder(list, -1, 0, now), isNull);
      expect(titles(list), ['A', 'B', 'C']);
    });

    test('置顶与普通混排时：置顶优先，且拖动限制在各自区间内', () {
      final list = [
        WorkItem(title: 'P1', pinned: true, sortKey: 400),
        WorkItem(title: 'P2', pinned: true, sortKey: 300),
        WorkItem(title: 'N1', sortKey: 200),
        WorkItem(title: 'N2', sortKey: 100),
      ]..sort(compareWorkItems);

      // 置顶项试图拖到普通区，限制在置顶区末尾
      final movedPin = applyReorder(list, 0, 4, now);
      expect(movedPin!.title, 'P1');
      expect(titles(list), ['P2', 'P1', 'N1', 'N2']);

      // 普通项试图拖到置顶区，限制在普通区首位
      final movedNormal = applyReorder(list, 3, 0, now);
      expect(movedNormal!.title, 'N2');
      expect(titles(list), ['P2', 'P1', 'N2', 'N1']);
    });
  });

  group('writeSortKeys', () {
    test('越靠前数值越大，且间隔 1 严格递减', () {
      final now = DateTime(2026, 10, 2, 12, 0, 0);
      final list = [
        WorkItem(title: 'A'),
        WorkItem(title: 'B'),
        WorkItem(title: 'C'),
      ];
      writeSortKeys(list, now);
      final base = now.millisecondsSinceEpoch.toDouble();
      expect(list[0].sortKey, base);
      expect(list[1].sortKey, base - 1);
      expect(list[2].sortKey, base - 2);
    });

    test('新写的值大于历史值（历史值都来自更早时刻）', () {
      final old = WorkItem(title: '旧', sortKey: 100);
      final now = DateTime.fromMillisecondsSinceEpoch(1000);
      writeSortKeys([old], now);
      expect(old.sortKey, 1000);
    });
  });
}
