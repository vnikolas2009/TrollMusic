import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/lyrics_job.dart';
import '../../app/providers.dart';
import '../../app/settings_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../services/ytmusic/yt_import.dart';
import '../playlist/playlist_screen.dart';

/// Импорт плейлиста YouTube Music по ссылке и настройки обхода блокировок.
class YtImportScreen extends ConsumerStatefulWidget {
  const YtImportScreen({super.key});

  @override
  ConsumerState<YtImportScreen> createState() => _YtImportScreenState();
}

class _YtImportScreenState extends ConsumerState<YtImportScreen> {
  final _link = TextEditingController();
  bool _busy = false;
  String _status = '';
  String? _error;
  YtImportResult? _result;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    setState(() => _link.text = text);
  }

  Future<void> _import() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
      _status = 'Подключаюсь…';
    });
    try {
      final result = await ref.read(ytImportProvider).importPlaylist(
        _link.text,
        onProgress: (status) {
          if (mounted) setState(() => _status = status);
        },
      );
      if (!mounted) return;
      setState(() => _result = result);
      if (ref.read(settingsProvider).autoLyrics) {
        ref.read(lyricsJobProvider.notifier).run(result.playlist.tracks);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openPlaylist(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PlaylistScreen(id: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final yt = ref.watch(ytProvider);
    final result = _result;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('YouTube Music')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Вставьте ссылку на плейлист из YouTube Music (music.youtube.com/'
            'playlist?list=…). Треки появятся в медиатеке и в новом плейлисте, '
            'играют по сети, тексты ищутся как обычно.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _link,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _import(),
            decoration: InputDecoration(
              hintText: 'https://music.youtube.com/playlist?list=…',
              suffixIcon: IconButton(
                tooltip: 'Вставить из буфера',
                icon: const Icon(Icons.content_paste_rounded),
                onPressed: _busy ? null : _paste,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.textPrimary,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(46),
              shape: const StadiumBorder(),
            ),
            onPressed: _busy ? null : _import,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : const Icon(Icons.download_rounded),
            label: Text(_busy ? 'Импортирую…' : 'Импортировать'),
          ),
          if (_busy && _status.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_status, style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          ],
          if (result != null) ...[
            const SizedBox(height: 16),
            Text(
              '«${result.playlist.title}»: треков ${result.playlist.tracks.length}, '
              'новых ${result.added}, уже были ${result.updated}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: BorderSide(color: AppColors.surfaceHigh),
                minimumSize: const Size.fromHeight(46),
                shape: const StadiumBorder(),
              ),
              onPressed: () => _openPlaylist(result.playlist.id),
              icon: const Icon(Icons.queue_music_rounded),
              label: const Text('Открыть плейлист'),
            ),
          ],
          const SizedBox(height: 28),
          const Text(
            'Обход блокировок без VPN',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
          ),
          const SizedBox(height: 4),
          Text(
            'Запросы к YouTube идут через локальный прокси внутри приложения. '
            'Работает не у всех провайдеров: если YouTube всё равно недоступен, '
            'нужен VPN.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.4),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Обход блокировок'),
            subtitle: const Text('DNS поверх HTTPS вместо DNS провайдера'),
            value: yt.bypassEnabled,
            onChanged: (value) => setState(() => yt.setBypass(value)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Разбиение TLS'),
            subtitle: const Text('Имя сайта уходит двумя пакетами: DPI его не видит'),
            value: yt.splitEnabled,
            onChanged: yt.bypassEnabled ? (value) => setState(() => yt.setSplit(value)) : null,
          ),
        ],
      ),
    );
  }
}
