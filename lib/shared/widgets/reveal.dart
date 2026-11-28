import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_motion.dart';

/// Плавное раскрытие: блок сначала не занимает места, затем высота
/// увеличивается, а содержимое проявляется со сдвигом снизу. Нужен для
/// перевода строк текста, чтобы они не «выскакивали» при включении.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.delay = Duration.zero});

  final Widget child;

  /// Задержка перед раскрытием (для каскада по строкам).
  final Duration delay;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> {
  bool _shown = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      // Первый кадр рисуем свёрнутым, чтобы анимация действительно шла.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _shown = true);
      });
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedSize(
      duration: AppMotion.slow,
      curve: AppMotion.emphasized,
      alignment: Alignment.topLeft,
      child: _shown
          ? TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: AppMotion.slow,
              curve: AppMotion.enter,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child),
              ),
              child: widget.child,
            )
          : const SizedBox(width: double.infinity),
    );
  }
}
