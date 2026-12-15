import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:progress_manager/docx_export.dart';
import 'package:progress_manager/docx_reader.dart';
import 'package:progress_manager/log_import.dart';
import 'package:progress_manager/models/work_item.dart';

void main() {
  group('日志行导入', () {
    test('完整回放：创建/进度/改名/状态/删除', () {
      final items = importFromLogLines([
        '作品进度日志（导出于 2026-09-06 15:02:00）',
        '2026-09-01 10:00:00  创建了《某剧》0',
        '2026-09-01 10:05:00  在《某剧》上标记了进度 1',
        '2026-09-02 11:00:00  编辑了《某剧》：标题「某剧」→「某剧·重制」，总共 0 → 12',
        '2026-09-03 12:00:00  在《某剧·重制》上标记了进度 12 / 12，状态变为已完成',
        '2026-09-04 13:00:00  创建了《某书》3 / 20（状态 搁置）',
        '2026-09-05 14:00:00  编辑了《某书》：状态 搁置 → 进行中',
        '2026-09-06 15:00:00  创建了《临时》0',
        '2026-09-06 15:01:00  删除了《临时》（当时 0）',
      ]);

      expect(items.length, 2);

      final drama = items.firstWhere((e) => e.title == '某剧·重制');
      expect(drama.current, 12);
      expect(drama.total, 12);
      expect(drama.status, WorkStatus.finished);
      expect(drama.createdAt, DateTime.parse('2026-09-01T10:00:00'));

      final book = items.firstWhere((e) => e.title == '某书');
      expect(book.current, 3);
      expect(book.total, 20);
      expect(book.status, WorkStatus.inProgress);
      expect(book.createdAt, DateTime.parse('2026-09-04T13:00:00'));
    });

    test('创建时就是搁置/完成状态', () {
      final items = importFromLogLines([
        '2026-09-01 10:00:00  创建了《旧剧》5 / 20（状态 搁置）',
        '2026-09-01 10:01:00  创建了《完坑》10 / 10（状态 已完成）',
        '2026-09-01 10:02:00  创建了《普通》1',
      ]);
      expect(items[0].status, WorkStatus.paused);
      expect(items[1].status, WorkStatus.finished);
      expect(items[2].status, WorkStatus.inProgress);
    });

    test('进度到总进度自动视为完成（无状态备注时）', () {
      final items = importFromLogLines([
        '2026-09-01 10:00:00  创建了《剧》0 / 3',
        '2026-09-01 10:10:00  在《剧》上标记了进度 3 / 3',
      ]);
      expect(items.single.status, WorkStatus.finished);
    });

    test('小数进度、标题含特殊符号', () {
      final items = importFromLogLines([
        '2026-09-01 10:00:00  创建了《猫 & 狗 2》2.5 / 8.5',
        '2026-09-01 10:10:00  在《猫 & 狗 2》上标记了进度 3.5 / 8.5',
      ]);
      expect(items.single.title, '猫 & 狗 2');
      expect(items.single.current, 3.5);
      expect(items.single.total, 8.5);
    });

    test('无法识别的行被跳过，不影响其余解析', () {
      final items = importFromLogLines([
        '随便一行',
        '2026-09-01 10:00:00  查看了《某剧》（无改动）',
        '2026-09-01 10:01:00  未来版本的日志内容',
        '2026-09-01 10:02:00  创建了《某剧》1',
      ]);
      expect(items.single.title, '某剧');
    });

    test('状态变更把 sortKey 提到新分组顶部', () {
      final items = importFromLogLines([
        '2026-09-01 10:00:00  创建了《甲》1',
        '2026-09-01 10:01:00  创建了《乙》1',
        '2026-09-02 10:00:00  编辑了《甲》：状态 进行中 → 搁置',
      ]);
      final jia = items.firstWhere((e) => e.title == '甲');
      expect(jia.status, WorkStatus.paused);
      expect(
          jia.sortKey,
          DateTime.parse('2026-09-02T10:00:00').millisecondsSinceEpoch
              .toDouble());
    });

    test('拖动排序行回放：置顶 + 组内换位', () {
      final items = importFromLogLines([
        '2026-09-01 10:00:00  创建了《A》1',
        '2026-09-01 10:01:00  创建了《B》1',
        '2026-09-01 10:02:00  创建了《C》1',
        '2026-09-01 11:00:00  调整了《A》的顺序：第 1 位（状态 进行中）',
        '2026-09-01 12:00:00  调整了《B》的顺序：第 2 位（状态 进行中）',
      ]);

      List<String> topDown() {
        final group = items
            .where((e) => e.status == WorkStatus.inProgress)
            .toList()
          ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
        return [for (final e in group) e.title];
      }

      // 创建序本是 C、B、A 在上；A 拖到顶 → A、C、B；再把 B 拖到第 2 位 → A、B、C。
      expect(topDown(), ['A', 'B', 'C']);
      expect(
          items.firstWhere((e) => e.title == 'A').sortKey,
          DateTime.parse('2026-09-01T12:00:00').millisecondsSinceEpoch
              .toDouble());
    });

    test('置顶、取消置顶与完成后自动取消置顶的日志回放', () {
      final items = importFromLogLines([
        '2026-09-01 10:00:00  创建了《甲》1 / 3',
        '2026-09-01 10:01:00  创建了《乙》1 / 3',
        '2026-09-01 10:02:00  置顶了《甲》',
        '2026-09-01 10:03:00  编辑了《乙》：置顶',
        '2026-09-01 10:04:00  取消置顶了《乙》',
        '2026-09-01 10:05:00  在《甲》上标记了进度 3 / 3，状态变为已完成',
      ]);

      final jia = items.firstWhere((e) => e.title == '甲');
      final yi = items.firstWhere((e) => e.title == '乙');
      expect(jia.status, WorkStatus.finished);
      expect(jia.pinned, isFalse);
      expect(yi.status, WorkStatus.inProgress);
      expect(yi.pinned, isFalse);
    });
  });

  group('docx 读取（导出→导入 互通）', () {
    test('buildDocx 生成的文件能被 readDocxText 读回', () {
      final lines = [
        '2026-09-01 10:00:00  创建了《A&B <C> "D"》3 / 4',
        '2026-09-01 10:05:00  编辑了《A&B <C> "D"》：状态 搁置 → 进行中',
      ];
      final bytes = buildDocx(
        title: '作品进度日志（导出于 2026-09-01 11:00:00）',
        paragraphs: lines,
      );

      final back = readDocxText(bytes);
      expect(back.first, '作品进度日志（导出于 2026-09-01 11:00:00）');
      expect(back.sublist(1), lines);

      // 再走一遍完整导入链路。
      final items = importFromLogLines(back);
      expect(items.single.title, 'A&B <C> "D"');
      expect(items.single.status, WorkStatus.inProgress);
    });

    test('非日志 docx 抛 FormatException', () {
      expect(
        () => readDocxText(Uint8List.fromList([1, 2, 3])),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
