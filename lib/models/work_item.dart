import 'dart:math';

/// 作品的观看/阅读状态。
enum WorkStatus {
  inProgress('进行中'),
  paused('搁置'),
  finished('已完成');

  const WorkStatus(this.label);

  final String label;

  static WorkStatus fromName(String? name) =>
      WorkStatus.values.firstWhere((s) => s.name == name,
          orElse: () => WorkStatus.inProgress);
}

/// 一条通用的作品进度记录。
///
/// 只有 [current]（当前）和 [total]（总共）两个进度字段。
/// [total] 默认 1，输入侧也不允许为 0；历史数据里可能仍是 0，
/// 表示"总进度未知"（不封顶、不自动完成），读写路径对此保持兼容。
class WorkItem {
  WorkItem({
    String? id,
    required this.title,
    this.current = 0,
    this.total = 1,
    this.status = WorkStatus.inProgress,
    bool pinned = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? sortKey,
  })  : id = id ?? _newId(),
        pinned = status == WorkStatus.inProgress && pinned,
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now(),
        sortKey = sortKey ??
            (createdAt ?? DateTime.now()).millisecondsSinceEpoch.toDouble();

  final String id;
  String title;
  double current;
  double total;
  WorkStatus status;

  /// 是否置顶：仅对「进行中」作品有效，列表内排在最前并以不同颜色高亮。
  bool pinned;

  /// 创建时间：仅作记录，也是旧数据 sortKey 的回落来源。
  DateTime createdAt;

  /// 最后一次改动时间，仅作记录，不参与排序。
  DateTime updatedAt;

  /// 组内排序键：只在同一状态分组内比较，数值越大越靠前。
  ///
  /// 规则（README「排序规则」有完整说明）：
  ///  1. 新建 → 等于创建时间（新的在组顶）；
  ///  2. 状态变更 → 改为变更时间（跳到新分组顶部）；
  ///  3. 手动拖动 → 整组按新顺序重写；
  ///  4. 编辑内容 / ±1 进度 → 永远不碰（顺序绝不跳动）。
  double sortKey;

  static final _random = Random();

  /// 时间戳 + 随机数，够本地唯一，不引入额外依赖。
  static String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_random.nextInt(0x7fffffff).toRadixString(36)}';

  /// 0~1 的完成度；总进度未知时返回 null。
  double? get fraction {
    if (total <= 0) return null;
    final f = current / total;
    if (f.isNaN || f.isInfinite) return null;
    return f.clamp(0.0, 1.0);
  }

  /// 例如 "12 / 48"；总进度未知时只有 "12"。
  String get progressText {
    final c = fmt(current);
    if (total <= 0) return c;
    return '$c / ${fmt(total)}';
  }

  /// 去掉多余的 .0（2.0 -> 2，2.5 -> 2.5）。
  static String fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'current': current,
        'total': total,
        'status': status.name,
        'pinned': pinned,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'sortKey': sortKey,
      };

  factory WorkItem.fromJson(Map<String, dynamic> json) {
    final updatedAt = DateTime.tryParse(json['updatedAt'] as String? ?? '');
    // 旧数据没有 createdAt：回落到 updatedAt（老数据当前看到的顺序）。
    final createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
    // 旧数据没有 sortKey：回落 createdAt（更旧回落 updatedAt），
    // 等价于旧版"创建时间倒序"，导入后顺序不变。
    final legacySort =
        (createdAt ?? updatedAt)?.millisecondsSinceEpoch.toDouble();
    final status = WorkStatus.fromName(json['status'] as String?);
    return WorkItem(
      id: json['id'] as String?,
      title: json['title'] as String? ?? '',
      current: (json['current'] as num?)?.toDouble() ?? 0,
      total: (json['total'] as num?)?.toDouble() ?? 0,
      status: status,
      pinned: (json['pinned'] as bool? ?? false) &&
          status == WorkStatus.inProgress,
      createdAt: createdAt ?? updatedAt,
      updatedAt: updatedAt,
      sortKey: (json['sortKey'] as num?)?.toDouble() ?? legacySort,
    );
  }
}
