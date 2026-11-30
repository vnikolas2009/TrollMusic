import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/lyrics_job.dart';
import '../../app/providers.dart';
import '../../app/settings_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/track.dart';
import '../../services/ytmusic/yt_import.dart';
import '../../services/ytmusic/yt_models.dart';
import '../../services/ytmusic/yt_services.dart';
import '../playlist/playlist_screen.dart';
import 'yt_login_screen.dart';

/// Импорт из YouTube Music: плейлист по ссылке, личная библиотека после входа
/// в аккаунт и настройки обхода блокировок.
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
  List<YtImportResult> _results = const [];

  List<YtPlaylist>? _library;
  bool _libraryLoading = false;
  String? _libraryError;
  final _selected = <String>{};

  @override
  void initState() {
    super.initState();
    if (ref.read(ytProvider).signedIn) _loadLibrary();
  }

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

  Future<void> _signIn() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const YtLoginScreen()),
    );
    if (!mounted) return;
    setState(() {});
    if (ok == true) _loadLibrary();
  }

  Future<void> _signOut() async {
    await ref.read(ytProvider).signOut();
    if (!mounted) return;
    setState(() {
      _library = null;
      _libraryError = null;
      _selected.clear();
    });
  }

  Future<void> _loadLibrary() async {
    if (_libraryLoading) return;
    setState(() {
      _libraryLoading = true;
      _libraryError = null;
    });
    try {
      final playlists = await ref.read(ytProvider).tube.libraryPlaylists();
      if (!mounted) return;
      setState(() => _library = [
            const YtPlaylist(id: ytLikedPlaylistId, title: 'Понравившиеся'),
            ...playlists,
          ]);
    } catch (e) {
      if (mounted) setState(() => _libraryError = e.toString());
    } finally {
      if (mounted) setState(() => _libraryLoading = false);
    }
  }

  void _toggleAll() {
    final library = _library;
    if (library == null) return;
    setState(() {
      if (_selected.length == library.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(library.map((p) => p.id));
      }
    });
  }

  /// Импортирует плейлисты по очереди. Ошибка одного не останавливает
  /// остальные, кроме истёкшего сеанса: дальше он будет истекать у каждого.
  Future<void> _run(List<String> inputs) async {
    if (_busy || inputs.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _results = const [];
      _status = 'Подключаюсь…';
    });

    final results = <YtImportResult>[];
    final failures = <String>[];
    for (var i = 0; i < inputs.length; i++) {
      if (!mounted) return;
      final prefix = inputs.length > 1 ? 'Плейлист ${i + 1} из ${inputs.length}: ' : '';
      try {
        final result = await ref.read(ytImportProvider).importPlaylist(
          inputs[i],
          onProgress: (status) {
            if (mounted) setState(() => _status = '$prefix$status');
          },
        );
        results.add(result);
        if (mounted) setState(() => _results = List.of(results));
      } on YtAuthExpired catch (e) {
        failures.add(e.message);
        break;
      } catch (e) {
        failures.add(e.toString());
      }
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failures.isEmpty ? null : failures.join('\n');
    });
    if (results.isNotEmpty && ref.read(settingsProvider).autoLyrics) {
      final tracks = <Track>[for (final r in results) ...r.playlist.tracks];
      ref.read(lyricsJobProvider.notifier).run(tracks);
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

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('YouTube Music')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ..._accountSection(yt.signedIn),
          const SizedBox(height: 24),
          const Text(
            'Плейлист по ссылке',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
          ),
          const SizedBox(height: 4),
          Text(
            'Вставьте ссылку на плейлист из YouTube Music (music.youtube.com/'
            'playlist?list=…). Треки появятся в медиатеке и в новом плейлисте, '
            'играют по сети, тексты ищутся как обычно.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _link,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _run([_link.text]),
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
          _importButton(
            label: 'Импортировать',
            onPressed: () => _run([_link.text]),
          ),
          if (_busy && _status.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_status, style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          ],
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final result in _results)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.queue_music_rounded),
                title: Text(result.playlist.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  'Треков ${result.playlist.tracks.length}, новых ${result.added}, '
                  'уже были ${result.updated}',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openPlaylist(result.playlist.id),
              ),
          ],
          const SizedBox(height: 28),
          ..._bypassSection(yt),
        ],
      ),
    );
  }

  Widget _importButton({
    required String label,
    required VoidCallback onPressed,
    bool enabled = true,
  }) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.textPrimary,
        foregroundColor: Colors.black,
        minimumSize: const Size.fromHeight(46),
        shape: const StadiumBorder(),
      ),
      onPressed: _busy || !enabled ? null : onPressed,
      icon: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
            )
          : const Icon(Icons.download_rounded),
      label: Text(_busy ? 'Импортирую…' : label),
    );
  }

  List<Widget> _accountSection(bool signedIn) {
    const heading = Text(
      'Аккаунт',
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
    );

    if (!signedIn) {
      return [
        heading,
        const SizedBox(height: 4),
        Text(
          'Войдите, чтобы импортировать личные плейлисты и «Понравившиеся». '
          'Сеанс хранится только на устройстве, в защищённом хранилище.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.textPrimary,
            side: BorderSide(color: AppColors.surfaceHigh),
            minimumSize: const Size.fromHeight(46),
            shape: const StadiumBorder(),
          ),
          onPressed: _signIn,
          icon: const Icon(Icons.login_rounded),
          label: const Text('Войти в аккаунт'),
        ),
      ];
    }

    final library = _library;
    return [
      Row(
        children: [
          const Expanded(child: heading),
          TextButton(onPressed: _busy ? null : _signOut, child: const Text('Выйти')),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        'Аккаунт подключён. Отметьте плейлисты для импорта.',
        style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
      ),
      const SizedBox(height: 8),
      if (_libraryLoading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_libraryError != null) ...[
        Text(_libraryError!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _loadLibrary, child: const Text('Повторить')),
      ],
      if (library != null) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy ? null : _toggleAll,
            child: Text(_selected.length == library.length ? 'Снять выбор' : 'Выбрать все'),
          ),
        ),
        for (final playlist in library)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(playlist.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            value: _selected.contains(playlist.id),
            onChanged: _busy
                ? null
                : (value) => setState(() {
                      value == true ? _selected.add(playlist.id) : _selected.remove(playlist.id);
                    }),
          ),
        const SizedBox(height: 8),
        _importButton(
          label: 'Импортировать выбранные (${_selected.length})',
          enabled: _selected.isNotEmpty,
          onPressed: () => _run([
            for (final playlist in library)
              if (_selected.contains(playlist.id)) playlist.id,
          ]),
        ),
      ],
    ];
  }

  List<Widget> _bypassSection(YtServices yt) {
    return [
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
    ];
  }
}
