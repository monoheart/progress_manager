import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models/work_item.dart';

/// 把所有记录以 JSON 文件存在应用文档目录，不依赖网络。
class Storage {
  static const _fileName = 'works.json';

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<List<WorkItem>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return [];
      final text = await file.readAsString();
      if (text.trim().isEmpty) return [];
      final list = jsonDecode(text) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(WorkItem.fromJson)
          .toList();
    } catch (_) {
      // 文件损坏等情况不阻塞启动，返回空列表。
      return [];
    }
  }

  Future<void> save(List<WorkItem> items) async {
    final file = await _file();
    final data = jsonEncode(items.map((e) => e.toJson()).toList());
    await file.writeAsString(data, flush: true);
  }
}
