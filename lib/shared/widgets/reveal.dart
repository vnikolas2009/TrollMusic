import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_motion.dart';

/// Плавное появление и исчезновение строки перевода: высота раскрывается
/// (или сворачивается), а текст проявляется со сдвигом снизу (и уходит
/// обратно). Пока значение [text] не пусто, строка показана; когда оно
/// становится пустым, строка сворачивается и только потом убирается из
/// дерева. Так перевод не «выскакивает» и не «пропадает» рывком.
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.text,
    required this.style,
    this.delay = Duration.zero,
    this.padding = const EdgeInsets.only(top: 3),
  });

  /// Текст перевода; `null` или пустая строка — строка скрыта.
  final String? text;
  final TextStyle style;
  final EdgeInsets padding;

  /// Задержка перед появлением и исчезновением (каскад по строкам).
  final Duration delay;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> {
  /// Последний непустой текст: нужен, пока строка сворачивается.
  String? _last;
  bool _shown = false;
  Timer? _timer;

  bool _has(String? value) => value != null && value.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_has(widget.text)) {
      _last = widget.text;
      _schedule(show: true);
    }
  }

  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (_has(widget.text)) {
      _last = widget.text;
      if (!_shown) _schedule(show: true);
    } else if (_shown || _last != null) {
      _schedule(show: false);
    }
  }

  void _schedule({required bool show}) {
    _timer?.cancel();
    void apply() {
      if (mounted) setState(() => _shown = show);
    }

    if (widget.delay == Duration.zero) {
      // Первый кадр рисуем в прежнем состоянии, чтобы анимация действительно шла.
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      _timer = Timer(widget.delay, apply);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final noAnimation = MediaQuery.disableAnimationsOf(context);
    if (noAnimation) {
      return _has(widget.text)
          ? Padding(padding: widget.padding, child: Text(widget.text!, style: widget.style))
          : const SizedBox.shrink();
    }
    final text = _last;
    if (text == null) return const SizedBox.shrink();

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: _shown ? 1 : 0),
      duration: AppMotion.slow,
      curve: AppMotion.enter,
      onEnd: () {
        if (!_shown && mounted && !_has(widget.text)) setState(() => _last = null);
      },
      builder: (context, t, child) => ClipRect(
        child: Align(
          alignment: Alignment.topLeft,
          heightFactor: t,
          child: Opacity(
            opacity: t,
            child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child),
          ),
        ),
      ),
      child: Padding(
        padding: widget.padding,
        child: Text(text, style: widget.style),
      ),
    );
  }
}
