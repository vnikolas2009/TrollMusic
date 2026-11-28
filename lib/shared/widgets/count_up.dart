import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../core/theme/app_motion.dart';

/// Число, которое плавно «набегает» до значения и так же плавно меняется,
/// когда значение обновляется. Без анимаций показывает сразу итог.
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return Text('$value', style: style);
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: value),
      duration: AppMotion.slower,
      curve: AppMotion.emphasized,
      builder: (context, v, _) => Text(
        '$v',
        style: style?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]) ??
            const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    );
  }
}
