import 'dart:math' as math show pi;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/gen/app_localizations.dart';
import '../compatibility/compatibility_engine.dart';
import '../theme/app_motion.dart';
import '../theme/app_semantic_colors.dart';

class CompatibilityRing extends ConsumerStatefulWidget {
  const CompatibilityRing({
    required this.percentage,
    this.size = 72,
    this.strokeWidth = 5,
    super.key,
  });

  /// Null shows "New", and so does a score of 0%, see [shownScore].
  final double? percentage;
  final double size;
  final double strokeWidth;

  @override
  ConsumerState<CompatibilityRing> createState() => _CompatibilityRingState();
}

class _CompatibilityRingState extends ConsumerState<CompatibilityRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _animation;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.compatibilityRing,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.paperOut,
    );
    // The reduce-motion preference is not readable before
    // didChangeDependencies, which runs before the first build, so the arc
    // never paints a frame it should have skipped.
    _controller.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AppMotion.reduceMotion(context);
    if (reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    if (reduce) {
      // Settle the arc instantly instead of animating into it. Turning the
      // preference back off does not replay the entrance: the ring is
      // already at the value the entrance ends on.
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant CompatibilityRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.percentage != widget.percentage) {
      if (_reduceMotion) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percentage = shownScore(widget.percentage);
    final color = percentage == null
        ? AppSemanticColors.clayFor(theme.brightness)
        : compatibilityScoreColor(percentage, brightness: theme.brightness);

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _animation,
            builder: (context, _) {
              final animatedValue =
                  ((percentage ?? 0) / 100) * _animation.value;
              return CustomPaint(
                size: Size(widget.size, widget.size),
                painter: _ArcPainter(
                  progress: animatedValue.clamp(0.0, 1.0),
                  color: color,
                  strokeWidth: widget.strokeWidth,
                  backgroundColor: color.withValues(alpha: 0.15),
                ),
              );
            },
          ),
          Text(
            percentage == null
                ? AppLocalizations.of(context).badgeNew
                : '${percentage.round()}%',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
              fontSize: percentage == null
                  ? widget.size * 0.20
                  : widget.size * 0.22,
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter that draws an animated arc (circular progress).
class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
    required this.backgroundColor,
  });

  final double progress;
  final Color color;
  final double strokeWidth;
  final Color backgroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;

    // Background track
    final bgPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, bgPaint);

    // Foreground arc
    final fgPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    const startAngle = -math.pi / 2; // 12 o'clock
    final sweepAngle = 2 * math.pi * progress;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      fgPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ArcPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
