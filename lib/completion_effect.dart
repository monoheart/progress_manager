import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 完成一部作品时的克制提示：简约勾勒对勾动画 + 轻量卡片，无烟花粒子。
///
/// 展示约 1.9 秒后轻柔淡出，点击任意位置可提前关闭。
void showCompletionEffect(
  BuildContext context, {
  required String title,
  required String progressText,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  HapticFeedback.mediumImpact();

  late OverlayEntry entry;
  var removed = false;
  void remove() {
    if (removed) return;
    removed = true;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (context) => _CompletionOverlay(
      title: title,
      progressText: progressText,
      onDone: remove,
    ),
  );
  overlay.insert(entry);
}

class _CompletionOverlay extends StatefulWidget {
  const _CompletionOverlay({
    required this.title,
    required this.progressText,
    required this.onDone,
  });

  final String title;
  final String progressText;
  final VoidCallback onDone;

  @override
  State<_CompletionOverlay> createState() => _CompletionOverlayState();
}

class _CompletionOverlayState extends State<_CompletionOverlay>
    with SingleTickerProviderStateMixin {
  static const _totalDuration = Duration(milliseconds: 1900);

  late final AnimationController _controller;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _totalDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onDone();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _dismissNow() {
    if (_dismissing) return;
    _dismissing = true;
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _dismissNow,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;

          // 0.00 -> 0.14 轻柔上浮淡入，0.82 -> 1.00 淡出
          final enter = Curves.easeOutCubic.transform((t / 0.14).clamp(0.0, 1.0));
          final exit = Curves.easeIn.transform(((t - 0.82) / 0.18).clamp(0.0, 1.0));
          final opacity = (enter * (1.0 - exit)).clamp(0.0, 1.0);
          final translateY = (1.0 - enter) * 10.0 - exit * 6.0;

          // 圆环与对勾在 0.06 -> 0.42 之间顺滑勾勒完成
          final checkProgress =
              Curves.easeOutCubic.transform(((t - 0.06) / 0.36).clamp(0.0, 1.0));

          return Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.12 * opacity),
                ),
                Center(
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(0, translateY),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 216,
                          maxWidth: 288,
                        ),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 32),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 22,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: scheme.outlineVariant,
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 20,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 44,
                                height: 44,
                                child: CustomPaint(
                                  painter: _CheckStrokePainter(
                                    progress: checkProgress,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                widget.title,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '已完成 · ${widget.progressText}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 极简圆环 + 对勾线条勾勒动画。
class _CheckStrokePainter extends CustomPainter {
  const _CheckStrokePainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2 - 2;

    // 淡底圆
    final bgPaint = Paint()
      ..color = color.withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, bgPaint);

    // 外圈描边（前 55% 进度画完）
    final ringT = (progress / 0.55).clamp(0.0, 1.0);
    if (ringT > 0) {
      final ringPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -pi / 2,
        2 * pi * ringT,
        false,
        ringPaint,
      );
    }

    // 对勾笔画（后 50% 进度画完）
    final tickT = ((progress - 0.45) / 0.55).clamp(0.0, 1.0);
    if (tickT > 0) {
      final p1 = Offset(size.width * 0.29, size.height * 0.52);
      final p2 = Offset(size.width * 0.44, size.height * 0.66);
      final p3 = Offset(size.width * 0.72, size.height * 0.36);

      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy);

      final metric = path.computeMetrics().first;
      final drawn = metric.extractPath(0, metric.length * tickT);

      final tickPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(drawn, tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckStrokePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
