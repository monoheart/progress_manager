import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'docx_export.dart';
import 'docx_reader.dart';
import 'log_import.dart';
import 'log_store.dart';
import 'models/work_item.dart';
import 'native_saver.dart';

/// 隐藏的操作日志页：查看全部历史，可导出为 Word、从日志文件导入数据。
class LogPage extends StatefulWidget {
  const LogPage({
    super.key,
    required this.store,
    this.currentCount = 0,
    this.onImported,
  });

  final LogStore store;

  /// 导入前的记录条数，用于覆盖提示。
  final int currentCount;

  /// 导入成功后的回调：作品列表 + 来源文件名。
  final void Function(List<WorkItem> items, String source)? onImported;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  bool _exporting = false;
  bool _importing = false;

  Future<void> _export() async {
    final entries = widget.store.entries;
    if (entries.isEmpty) {
      _toast('暂无日志可导出');
      return;
    }
    setState(() => _exporting = true);
    try {
      final now = DateTime.now();
      final bytes = buildDocx(
        title: '作品进度日志（导出于 ${LogEntryDisplay.time(now)}）',
        paragraphs: [for (final e in entries) e.display],
      );
      final saved = await NativeSaver.save(
        suggestedName: exportFileName(now),
        bytes: bytes,
      );
      if (!mounted) return;
      if (saved == null) {
        _toast('已取消导出');
      } else {
        _toast('已导出到\n$saved');
      }
    } catch (e) {
      if (mounted) _toast('导出失败：$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final picked = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: '日志', extensions: ['docx']),
        ],
      );
      if (picked == null) return; // 用户取消。

      final lines = await _readLines(picked);
      if (lines == null) return; // 读不了，已提示。

      final items = importFromLogLines(lines);
      if (items.isEmpty) {
        _toast('这个文件里没有可识别的日志记录');
        return;
      }

      final confirmed = await _confirmOverwrite(items.length);
      if (confirmed != true) return;

      widget.onImported?.call(items, picked.name);
      if (mounted) _toast('已导入 ${items.length} 个作品');
    } catch (e) {
      if (mounted) _toast('导入失败：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// 读文件并解析出文本行；失败时提示并返回 null。
  Future<List<String>?> _readLines(XFile file) async {
    try {
      final bytes = await file.readAsBytes();
      return readDocxText(bytes);
    } on FormatException catch (e) {
      _toast(e.message);
      return null;
    } catch (e) {
      _toast('无法读取该文件：$e');
      return null;
    }
  }

  /// 导入前的覆盖确认。
  Future<bool?> _confirmOverwrite(int count) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导入将覆盖当前数据'),
        content: Text(
          '将用日志里的 $count 个作品替换当前的 ${widget.currentCount} 条记录，'
          '当前数据会被覆盖且无法恢复。\n\n操作日志本身不受影响，只会追加一条导入记录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('覆盖导入'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // 新的在上。
    final reversed = widget.store.entries.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('日志'),
        actions: [
          // 图标旁带文字，避免只看图标猜不出用途。
          TextButton.icon(
            onPressed: _importing ? null : _import,
            icon: _importing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('导入'),
          ),
          TextButton.icon(
            onPressed: _exporting ? null : _export,
            icon: _exporting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_alt, size: 18),
            label: const Text('导出'),
          ),
        ],
      ),
      body: reversed.isEmpty
          ? const Center(child: Text('还没有任何操作记录'))
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: reversed.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final e = reversed[index];
                return ListTile(
                  dense: true,
                  title: Text(e.message),
                  subtitle: Text(LogEntryDisplay.time(e.time)),
                );
              },
            ),
    );
  }
}

/// 时间展示小工具（LogPage 和导出共用）。
class LogEntryDisplay {
  static String time(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }
}
