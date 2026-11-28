import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../audio/audio_handler.dart';

/// Передаёт виджету домашнего экрана Android текущий трек и состояние
/// воспроизведения. На других платформах ничего не делает.
class NowPlayingWidgetSync {
  NowPlayingWidgetSync(this._audio);

  static const _channel = MethodChannel('trollmusic/widget');

  final TrollAudioHandler _audio;
  Timer? _debounce;

  void start() {
    if (!Platform.isAndroid) return;
    _audio.mediaItem.listen((_) => _schedule());
    _audio.playbackState.map((s) => s.playing).distinct().listen((_) => _schedule());
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _push);
  }

  Future<void> _push() async {
    final item = _audio.mediaItem.value;
    final art = item?.artUri;
    try {
      await _channel.invokeMethod<void>('update', {
        'title': item?.title ?? '',
        'artist': item?.artist ?? '',
        'playing': _audio.playbackState.value.playing,
        'cover': art != null && art.isScheme('file') ? art.toFilePath() : '',
      });
    } on MissingPluginException {
      // Канал недоступен (например, в тестах) — виджет просто не обновляется.
    } catch (e) {
      debugPrint('Виджет: $e');
    }
  }
}
