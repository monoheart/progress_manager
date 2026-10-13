/// 一条操作日志：[time] 时对作品做了 [message] 描述的操作。
class LogEntry {
  LogEntry(this.time, this.message);

  final DateTime time;
  final String message;

  /// 列表/导出用的展示文本："2026-09-23 21:30:15  观看了《xx》13/48"
  String get display =>
      '${formatTime(time)}  $message';

  static String formatTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'message': message,
      };

  factory LogEntry.fromJson(Map<String, dynamic> json) => LogEntry(
        DateTime.tryParse(json['time'] as String? ?? '') ?? DateTime.now(),
        json['message'] as String? ?? '',
      );
}
