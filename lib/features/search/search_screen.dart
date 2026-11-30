import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/settings_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/track_search.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/track.dart';
import '../../services/ytmusic/yt_import.dart';
import '../../services/ytmusic/yt_models.dart';
import '../../shared/widgets/track_actions.dart';
import '../../shared/widgets/tab_header.dart';
import '../../shared/widgets/track_tile.dart';
import '../library/track_list_screen.dart';

/// Где искать: в своей медиатеке или в каталоге YouTube Music.
enum _Source { library, ytMusic }

/// Поиск по медиатеке (названия, исполнители, альбомы и тексты песен) и по
/// YouTube Music: найденный трек добавляется в медиатеку и играет по сети.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';
  _Source _source = _Source.library;

  // Поиск YouTube Music. Номер запроса отбрасывает устаревшие ответы.
  Timer? _debounce;
  int _ytRequest = 0;
  List<YtTrack> _ytResults = const [];
  String? _ytContinuation;
  bool _ytLoading = false;
  String? _ytError;
  String _ytSearched = '';
  final Set<String> _adding = {};

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _set(String value) {
    _controller.text = value;
    _controller.selection = TextSelection.collapsed(offset: value.length);
    _onQueryChanged(value);
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    if (_source != _Source.ytMusic) return;
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      _ytRequest++;
      setState(() {
        _ytResults = const [];
        _ytContinuation = null;
        _ytLoading = false;
        _ytError = null;
        _ytSearched = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 600), _searchYt);
  }

  void _setSource(_Source source) {
    if (source == _source) return;
    setState(() => _source = source);
    if (source == _Source.ytMusic &&
        _query.trim().isNotEmpty &&
        _query.trim() != _ytSearched) {
      _searchYt();
    }
  }

  Future<void> _searchYt({bool more = false}) async {
    final query = _query.trim();
    if (query.isEmpty) return;
    _debounce?.cancel();
    final request = ++_ytRequest;
    final continuation = more ? _ytContinuation : null;
    setState(() {
      _ytLoading = true;
      _ytError = null;
      if (!more) {
        _ytResults = const [];
        _ytContinuation = null;
      }
    });
    try {
      final page = await ref
          .read(ytProvider)
          .tube
          .searchSongs(query, continuation: continuation);
      if (!mounted || request != _ytRequest) return;
      final seen = {for (final t in _ytResults) t.videoId};
      setState(() {
        _ytResults = [
          ..._ytResults,
          for (final t in page.items)
            if (seen.add(t.videoId)) t,
        ];
        _ytContinuation = page.continuation;
        _ytSearched = query;
        _ytLoading = false;
      });
    } catch (error) {
      if (!mounted || request != _ytRequest) return;
      setState(() {
        _ytError = error is YtException
            ? error.message
            : 'Не удалось выполнить поиск в YouTube Music';
        _ytLoading = false;
      });
    }
  }

  Future<void> _playYt(YtTrack item) async {
    if (!_adding.add(item.videoId)) return;
    setState(() {});
    try {
      final track = await ref.read(ytImportProvider).importTrack(item);
      if (!mounted) return;
      ref.read(settingsProvider).rememberQuery(_query.trim());
      await ref.read(audioHandlerProvider).playTrack(track);
    } catch (_) {
      if (mounted) _toast('Не удалось добавить трек');
    } finally {
      _adding.remove(item.videoId);
      if (mounted) setState(() {});
    }
  }

  Future<void> _addYt(YtTrack item) async {
    if (!_adding.add(item.videoId)) return;
    setState(() {});
    try {
      await ref.read(ytImportProvider).importTrack(item);
      if (mounted) _toast('Добавлено в медиатеку');
    } catch (_) {
      if (mounted) _toast('Не удалось добавить трек');
    } finally {
      _adding.remove(item.videoId);
      if (mounted) setState(() {});
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(tracksProvider).value ?? const <Track>[];
    final library = ref.watch(libraryProvider);
    final settings = ref.read(settingsProvider);
    final audio = ref.read(audioHandlerProvider);
    final current = ref.watch(currentTrackProvider).value;

    final result = searchLibrary(all, _query, library.lyricsFor);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          const TabHeader(title: 'Поиск'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _controller,
              onChanged: _onQueryChanged,
              onSubmitted: (v) {
                settings.rememberQuery(v.trim());
                if (_source == _Source.ytMusic) _searchYt();
              },
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: _source == _Source.ytMusic
                    ? 'Песня или исполнитель в YouTube Music'
                    : 'Трек, исполнитель, альбом или строчка из песни',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => _set(''),
                      ),
                filled: true,
                fillColor: AppColors.surfaceAlt,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Source>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _Source.library,
                    label: Text('Медиатека'),
                    icon: Icon(Icons.library_music_outlined, size: 18),
                  ),
                  ButtonSegment(
                    value: _Source.ytMusic,
                    label: Text('YouTube Music'),
                    icon: Icon(Icons.travel_explore_rounded, size: 18),
                  ),
                ],
                selected: {_source},
                onSelectionChanged: (set) => _setSource(set.first),
              ),
            ),
          ),
          Expanded(
            child: _source == _Source.ytMusic
                ? _ytBody(current)
                : _query.trim().isEmpty
                ? _Recent(
                    queries: settings.searchQueries,
                    onPick: _set,
                    onClear: () => setState(settings.clearSearchQueries),
                  )
                : result.isEmpty
                    ? Center(
                        child: Text(
                          'Ничего не найдено',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        children: [
                          if (result.artists.isNotEmpty) ...[
                            const _Header('Исполнители'),
                            for (final name in result.artists.take(5))
                              ListTile(
                                leading: const Icon(Icons.person_rounded),
                                title: Text(name),
                                onTap: () {
                                  settings.rememberQuery(_query.trim());
                                  Navigator.of(context).push(MaterialPageRoute(
                                    builder: (_) => TrackListScreen.artist(name: name),
                                  ));
                                },
                              ),
                          ],
                          if (result.tracks.isNotEmpty) ...[
                            const _Header('Треки'),
                            for (final (i, track) in result.tracks.take(50).indexed)
                              TrackTile(
                                index: i,
                                title: track.title,
                                artist: track.artist,
                                coverPath: track.artworkPath,
                                active: current?.id == track.id,
                                hasLyrics: library.hasLyrics(track.id),
                                onTap: () {
                                  settings.rememberQuery(_query.trim());
                                  audio.playTrack(track, contextQueue: result.tracks);
                                },
                                onMenu: () => showTrackActions(context, ref, track),
                              ),
                          ],
                          if (result.lyricMatches.isNotEmpty) ...[
                            const _Header('В текстах песен'),
                            for (final entry in result.lyricMatches.entries.take(30))
                              ListTile(
                                leading: const Icon(Icons.lyrics_outlined),
                                title: Text(entry.key.title,
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  '${entry.key.artist} · ${entry.value}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => audio.playTrack(entry.key),
                              ),
                          ],
                          const SizedBox(height: 96),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _ytBody(Track? current) {
    final library = ref.watch(libraryProvider);
    if (_query.trim().isEmpty) {
      return _Recent(
        queries: ref.read(settingsProvider).searchQueries,
        onPick: _set,
        onClear: () => setState(ref.read(settingsProvider).clearSearchQueries),
        emptyText: 'Ищите песни и исполнителей в YouTube Music.\n'
            'Найденный трек добавится в медиатеку и заиграет по сети',
      );
    }
    if (_ytResults.isEmpty) {
      if (_ytLoading) return const Center(child: CircularProgressIndicator());
      final text = _ytError ??
          (_ytSearched == _query.trim() ? 'Ничего не найдено' : null);
      if (text == null) return const SizedBox.shrink();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, height: 1.5),
              ),
              if (_ytError != null)
                TextButton(onPressed: _searchYt, child: const Text('Повторить')),
            ],
          ),
        ),
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        for (final (i, item) in _ytResults.indexed)
          Builder(builder: (context) {
            final id = ytTrackId(item.videoId);
            final inLibrary = library.trackById(id) != null;
            final busy = _adding.contains(item.videoId);
            return TrackTile(
              index: i,
              title: item.title,
              artist: item.artist,
              explicit: item.explicit,
              subtitleExtra:
                  item.duration == Duration.zero ? null : formatDuration(item.duration),
              active: current?.id == id,
              leading: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _RemoteCover(url: item.thumbUrl),
              ),
              onTap: () => _playYt(item),
              trailing: busy
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      onPressed: inLibrary ? null : () => _addYt(item),
                      tooltip: inLibrary ? 'Уже в медиатеке' : 'Добавить в медиатеку',
                      icon: Icon(inLibrary
                          ? Icons.check_rounded
                          : Icons.add_circle_outline_rounded),
                      color: AppColors.textTertiary,
                      visualDensity: VisualDensity.compact,
                    ),
            );
          }),
        if (_ytError != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _ytError!,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
        if (_ytLoading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_ytContinuation != null)
          Center(
            child: TextButton(
              onPressed: () => _searchYt(more: true),
              child: const Text('Показать ещё'),
            ),
          ),
        const SizedBox(height: 96),
      ],
    );
  }
}

/// Обложка из сети: у найденных треков файла ещё нет.
class _RemoteCover extends StatelessWidget {
  const _RemoteCover({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: 48,
      height: 48,
      color: AppColors.surfaceHigh,
      child: Icon(Icons.music_note_rounded, color: AppColors.textTertiary),
    );
    final address = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: address == null
          ? placeholder
          : Image.network(
              address,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              cacheWidth: 144,
              errorBuilder: (_, __, ___) => placeholder,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : placeholder,
            ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
        child: Text(
          text,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      );
}

class _Recent extends StatelessWidget {
  const _Recent({
    required this.queries,
    required this.onPick,
    required this.onClear,
    this.emptyText = 'Ищите по названию, исполнителю, альбому\nили по строчке из текста песни',
  });

  final List<String> queries;
  final ValueChanged<String> onPick;
  final VoidCallback onClear;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (queries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            emptyText,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, height: 1.5),
          ),
        ),
      );
    }
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
          child: Row(
            children: [
              const Expanded(
                child: Text('Недавние запросы',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              TextButton(onPressed: onClear, child: const Text('Очистить')),
            ],
          ),
        ),
        for (final q in queries)
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: Text(q),
            onTap: () => onPick(q),
          ),
      ],
    );
  }
}
