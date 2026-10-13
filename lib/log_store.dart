import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models/log_entry.dart';

/// 操作日志存储：追加式写入 logs.json，永远保留全部历史。
class LogStore {
  static const _fileName = 'logs.json';

  /// 按时间正序保存的全部日志。
  final List<LogEntry> entries = [];

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<void> load() async {
    entries.clear();
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final text = await file.readAsString();
      if (text.trim().isEmpty) return;
      final list = jsonDecode(text) as List<dynamic>;
      entries.addAll(list
          .whereType<Map<String, dynamic>>()
          .map(LogEntry.fromJson));
    } catch (_) {
      // 日志损坏不阻塞启动。
    }
  }

  /// 记录一条并立即落盘。
  Future<void> append(String message) async {
    entries.add(LogEntry(DateTime.now(), message));
    final file = await _file();
    final data = jsonEncode(entries.map((e) => e.toJson()).toList());
    await file.writeAsString(data, flush: true);
  }
}
