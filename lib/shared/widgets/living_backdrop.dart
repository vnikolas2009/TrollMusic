import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/appearance.dart';

/// Фон из цветов обложки: два-три мягких цветовых пятна медленно плывут
/// по экрану. Пока [animate] выключен (пауза, отключённые анимации)
/// пятна стоят на месте; смена цветов при новом треке плавная.
class LivingBackdrop extends StatefulWidget {
  const LivingBackdrop({
    super.key,
    required this.colors,
    required this.animate,
    required this.child,
  });

  final List<Color> colors;
  final bool animate;
  final Widget child;

  @override
  State<LivingBackdrop> createState() => _LivingBackdropState();
}

class _LivingBackdropState extends State<LivingBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );

  bool _running = false;

  void _sync(bool shouldRun) {
    if (shouldRun == _running) return;
    _running = shouldRun;
    if (shouldRun) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _color(int index) {
    if (widget.colors.isEmpty) return const Color(0xFF282828);
    return widget.colors[index % widget.colors.length];
  }

  @override
  Widget build(BuildContext context) {
    _sync(widget.animate && !MediaQuery.disableAnimationsOf(context));
    final strength = (0.55 * AppAppearance.fx).clamp(0.0, 0.7).toDouble();
    const fade = Duration(milliseconds: 900);

    return ColoredBox(
      color: AppColors.background,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: AppColors.tinted(_color(0))),
          duration: fade,
          builder: (context, a, _) => TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: AppColors.tinted(_color(1))),
            duration: fade,
            builder: (context, b, _) => TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: AppColors.tinted(_color(2))),
              duration: fade,
              builder: (context, c, _) => AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final t = _controller.value * 2 * math.pi;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      _blob(a!, Alignment(0.8 * math.cos(t), -0.7 + 0.35 * math.sin(t)), 1.25, strength),
                      _blob(b!, Alignment(-0.7 * math.sin(t + 1.7), 0.1 + 0.4 * math.cos(t + 1.7)), 1.15, strength * 0.85),
                      _blob(c!, Alignment(0.6 * math.cos(t + 3.4), 0.85 + 0.15 * math.sin(t + 3.4)), 1.3, strength * 0.7),
                      child!,
                    ],
                  );
                },
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _blob(Color color, Alignment center, double radius, double alpha) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: center,
          radius: radius,
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
        ),
      ),
    );
  }
}
