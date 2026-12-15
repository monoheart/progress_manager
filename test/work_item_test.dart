import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:progress_manager/docx_export.dart';
import 'package:progress_manager/models/log_entry.dart';
import 'package:progress_manager/models/work_item.dart';

void main() {
  group('WorkItem', () {
    test('进度文本与完成度', () {
      final item = WorkItem(title: '某剧', current: 12, total: 48);
      expect(item.progressText, '12 / 48');
      expect(item.fraction, closeTo(0.25, 1e-9));
    });

    test('总进度未知时 fraction 为 null', () {
      final item = WorkItem(title: '某书', current: 3, total: 0);
      expect(item.fraction, isNull);
      expect(item.progressText, '3');
    });

    test('JSON 往返保持字段', () {
      final item = WorkItem(
        title: '某游戏',
        current: 7,
        total: 20,
        status: WorkStatus.paused,
      );
      final back = WorkItem.fromJson(item.toJson());
      expect(back.id, item.id);
      expect(back.title, '某游戏');
      expect(back.current, 7);
      expect(back.total, 20);
      expect(back.status, WorkStatus.paused);
    });

    test('createdAt 往返保持，旧数据回落到 updatedAt', () {
      final item = WorkItem(
        title: '某剧',
        createdAt: DateTime.parse('2026-09-01T10:00:00'),
        updatedAt: DateTime.parse('2026-09-05T08:30:00'),
      );
      final back = WorkItem.fromJson(item.toJson());
      expect(back.createdAt, DateTime.parse('2026-09-01T10:00:00'));
      expect(back.updatedAt, DateTime.parse('2026-09-05T08:30:00'));

      // 旧版本存的数据没有 createdAt 字段。
      final old = WorkItem.fromJson({
        'title': '旧记录',
        'updatedAt': '2026-08-01T09:00:00.000',
      });
      expect(old.createdAt, DateTime.parse('2026-08-01T09:00:00.000'));
    });

    test('sortKey 往返保持；旧数据回落 createdAt（更旧回落 updatedAt）', () {
      final item = WorkItem(title: '某剧', sortKey: 1756700000000);
      expect(WorkItem.fromJson(item.toJson()).sortKey, 1756700000000);

      final old = WorkItem.fromJson({
        'title': '旧数据',
        'createdAt': '2026-09-01T10:00:00.000',
        'updatedAt': '2026-09-02T11:00:00.000',
      });
      expect(
          old.sortKey,
          DateTime.parse('2026-09-01T10:00:00').millisecondsSinceEpoch
              .toDouble());

      final oldest = WorkItem.fromJson({
        'title': '更旧',
        'updatedAt': '2026-08-01T09:00:00.000',
      });
      expect(
          oldest.sortKey,
          DateTime.parse('2026-08-01T09:00:00').millisecondsSinceEpoch
              .toDouble());
    });

    test('新建时 sortKey ≈ 创建时间（新的在组顶）', () {
      final item = WorkItem(title: '新');
      expect(
          (item.sortKey - item.createdAt.millisecondsSinceEpoch).abs(),
          lessThan(1000));
    });

    test('兼容旧数据里的 unit/note 字段（被忽略）', () {
      final back = WorkItem.fromJson({
        'title': '旧记录',
        'current': 5,
        'total': 10,
        'unit': '集',
        'note': '旧备注',
        'status': 'inProgress',
      });
      expect(back.title, '旧记录');
      expect(back.current, 5);
    });

    test('非法状态名回落到进行中', () {
      expect(WorkStatus.fromName('不存在'), WorkStatus.inProgress);
      expect(WorkStatus.fromName(null), WorkStatus.inProgress);
    });

    test('完成度超过 1 时截断为 1', () {
      final item = WorkItem(title: 'x', current: 60, total: 50);
      expect(item.fraction, 1.0);
    });

    test('total 默认 1；历史数据里的 0 仍按总进度未知处理', () {
      expect(WorkItem(title: '新').total, 1);
      expect(WorkItem(title: '旧', total: 0).fraction, isNull);
    });

    test('pinned 往返保持，且仅进行中有效（旧数据默认 false）', () {
      final pinned = WorkItem(title: '置顶剧', pinned: true);
      expect(pinned.pinned, isTrue);
      expect(WorkItem.fromJson(pinned.toJson()).pinned, isTrue);

      final finished = WorkItem(
        title: '完结剧',
        status: WorkStatus.finished,
        pinned: true,
      );
      expect(finished.pinned, isFalse);

      final legacy = WorkItem.fromJson({'title': '旧数据'});
      expect(legacy.pinned, isFalse);
    });
  });

  group('LogEntry', () {
    test('JSON 往返', () {
      final e = LogEntry(DateTime(2026, 9, 23, 21, 30, 5), '创建了《xx》');
      final back = LogEntry.fromJson(e.toJson());
      expect(back.time, e.time);
      expect(back.message, '创建了《xx》');
    });

    test('时间格式化', () {
      final e = LogEntry(DateTime(2026, 9, 3, 8, 5, 9), 'm');
      expect(e.display, '2026-09-03 08:05:09  m');
    });
  });

  group('docx 导出', () {
    test('文件名 savepoint + 时间', () {
      expect(exportFileName(DateTime(2026, 9, 23, 21, 30, 5)),
          'savepoint_20260923_213005.docx');
    });

    test('生成的 docx 是合法 zip，含 document.xml 与转义文本', () {
      final bytes = buildDocx(
        title: '标题 & <测试>',
        paragraphs: ['2026-09-23 21:30:00  观看了《某剧》13/48'],
      );
      expect(bytes, isA<Uint8List>());

      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toList();
      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('_rels/.rels'));
      expect(names, contains('word/document.xml'));

      final doc = utf8.decode(
          archive.files.firstWhere((f) => f.name == 'word/document.xml')
              .content as List<int>);
      expect(doc, contains('&amp; &lt;测试&gt;'));
      expect(doc, contains('观看了《某剧》13/48'));
    });
  });
}
