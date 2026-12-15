import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/work_item.dart';

/// 添加/编辑一条记录，以对话框形式弹出。
///
/// 返回 (item, delete)：保存返回修改后的条目（delete=false）；
/// 编辑时点"删除"返回原条目（delete=true），确认与删除由调用方处理。
class EditPage extends StatefulWidget {
  const EditPage({super.key, this.item});

  final WorkItem? item;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _current;
  late final TextEditingController _total;
  late WorkStatus _status;
  late bool _pinned;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _title = TextEditingController(text: item?.title ?? '');
    _current = TextEditingController(text: _num(item?.current ?? 0));
    _total = TextEditingController(text: _num(item?.total ?? 1));
    _status = item?.status ?? WorkStatus.inProgress;
    _pinned = _status == WorkStatus.inProgress && (item?.pinned ?? false);
  }

  @override
  void dispose() {
    _title.dispose();
    _current.dispose();
    _total.dispose();
    super.dispose();
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  double? _parse(TextEditingController c) {
    final v = double.tryParse(c.text.trim());
    if (v == null || v < 0) return null;
    return v;
  }

  String? _validateNumber(String? v) {
    final n = double.tryParse((v ?? '').trim());
    if (n == null || n < 0 || n.isNaN || n.isInfinite) {
      return '请输入不小于 0 的数字';
    }
    return null;
  }

  /// 总共必须大于 0（默认 1，不允许 0——0 会让进度条和自动完成失去依据）。
  String? _validateTotal(String? v) {
    final n = double.tryParse((v ?? '').trim());
    if (n == null || n <= 0 || n.isNaN || n.isInfinite) {
      return '请输入大于 0 的数字';
    }
    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final current = _parse(_current) ?? 0;
    var total = _parse(_total) ?? 1; // 校验已保证 > 0，这里只是兜底。
    if (current > total) total = current;

    final pinned = _status == WorkStatus.inProgress && _pinned;
    final existing = widget.item;
    final item = existing != null
        ? (existing
          ..title = _title.text.trim()
          ..current = current
          ..total = total
          ..status = _status
          ..pinned = pinned
          ..updatedAt = DateTime.now())
        : WorkItem(
            title: _title.text.trim(),
            current: current,
            total: total,
            status: _status,
            pinned: pinned,
          );
    Navigator.pop(context, (item: item, delete: false));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.item != null;
    return AlertDialog(
      title: Text(isEdit ? '编辑作品' : '添加作品'),
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _title,
                  autofocus: !isEdit,
                  decoration: const InputDecoration(labelText: '标题'),
                  textInputAction: TextInputAction.next,
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '标题不能为空' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _current,
                        decoration: const InputDecoration(labelText: '当前'),
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d*')),
                        ],
                        validator: _validateNumber,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _total,
                        decoration: const InputDecoration(labelText: '总共'),
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d*')),
                        ],
                        validator: _validateTotal,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<WorkStatus>(
                  value: _status,
                  decoration: const InputDecoration(labelText: '状态'),
                  items: [
                    for (final s in WorkStatus.values)
                      DropdownMenuItem(value: s, child: Text(s.label)),
                  ],
                  onChanged: (v) => setState(() {
                    _status = v ?? WorkStatus.inProgress;
                    if (_status != WorkStatus.inProgress) {
                      _pinned = false;
                    }
                  }),
                ),
                if (_status == WorkStatus.inProgress) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('置顶'),
                    subtitle: const Text('固定在「进行中」顶部并高亮区分'),
                    value: _pinned,
                    onChanged: (v) => setState(() => _pinned = v),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        // 删除入口（只在编辑已有条目时显示）；确认框由主页处理。
        if (isEdit)
          TextButton.icon(
            onPressed: () =>
                Navigator.pop(context, (item: widget.item!, delete: true)),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('删除'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
