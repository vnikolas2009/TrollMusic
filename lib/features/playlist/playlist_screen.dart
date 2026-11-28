import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../core/theme/app_motion.dart';
import '../../shared/widgets/cover_art.dart';
import '../../shared/widgets/entrance.dart';
import '../../shared/widgets/image_source_picker.dart';
import '../../shared/widgets/mini_player_bar.dart';
import '../../shared/widgets/pick_tracks_sheet.dart';
import '../../shared/widgets/playlist_cover.dart';
import '../../shared/widgets/press_scale.dart';
import '../../shared/widgets/track_actions.dart';
import '../../shared/widgets/track_tile.dart';

/// Плейлист: воспроизведение, добавление, порядок, переименование, удаление.
class PlaylistScreen extends ConsumerStatefulWidget {
  const PlaylistScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends ConsumerState<PlaylistScreen> {
  bool _reordering = false;

  Playlist? get _playlist => ref.read(libraryProvider).playlistById(widget.id);

  Future<void> _save(Playlist playlist) =>
      ref.read(libraryProvider).savePlaylist(playlist);

  /// Актуальные данные треков из медиатеки (теги и обложки могли измениться);
  /// удалённые с устройства треки отбрасываются.
  List<Track> _fresh(Playlist playlist) {
    final library = ref.read(libraryProvider);
    return [
      for (final t in playlist.tracks)
        if (library.trackById(t.id) != null) library.trackById(t.id)!,
    ];
  }

  Future<void> _rename(Playlist playlist) async {
    final name = await askText(
      context,
      title: 'Название плейлиста',
      initial: playlist.title,
    );
    if (name == null || name.isEmpty) return;
    await _save(playlist.copyWith(title: name));
  }

  Future<void> _delete(Playlist playlist) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Удалить плейлист?'),
        content: Text('«${playlist.title}» будет удалён. Треки останутся в медиатеке.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(libraryProvider).deletePlaylist(widget.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _addTracks(Playlist playlist) async {
    final have = playlist.tracks.map((t) => t.id).toSet();
    final candidates = ref
        .read(libraryProvider)
        .tracks
        .where((t) => !have.contains(t.id))
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('В медиатеке нет новых треков')),
      );
      return;
    }

    final picked = await pickTracks(
      context,
      candidates: candidates,
      title: 'Добавить в «${playlist.title}»',
    );
    if (picked == null || picked.isEmpty) return;
    await _save(playlist.copyWith(tracks: [...playlist.tracks, ...picked]));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Добавлено треков: ${picked.length}')),
    );
  }

  /// Выбор своей обложки плейлиста: из медиатеки или из файлов.
  Future<void> _changeCover(Playlist playlist) async {
    final path = await pickImagePath(context, title: 'Обложка плейлиста');
    if (path == null || !mounted) return;
    final storage = ref.read(storageProvider);
    try {
      final saved = await storage.savePlaylistCover(playlist.id, File(path));
      await storage.deletePlaylistCover(playlist.coverPath);
      await _save(playlist.copyWith(coverPath: saved));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сменить обложку: $e')),
      );
    }
  }

  Future<void> _clearCover(Playlist playlist) async {
    await ref.read(storageProvider).deletePlaylistCover(playlist.coverPath);
    await _save(playlist.copyWith(clearCover: true));
  }

  Future<void> _removeAt(Playlist playlist, int index) async {
    final tracks = [...playlist.tracks]..removeAt(index);
    await _save(playlist.copyWith(tracks: tracks));
  }

  Future<void> _move(Playlist playlist, int oldIndex, int newIndex) async {
    final tracks = [...playlist.tracks];
    if (newIndex > oldIndex) newIndex -= 1;
    tracks.insert(newIndex, tracks.removeAt(oldIndex));
    await _save(playlist.copyWith(tracks: tracks));
  }

  @override
  Widget build(BuildContext context) {
    // Перерисовка при любом изменении плейлистов и медиатеки.
    ref.watch(playlistsProvider);
    ref.watch(tracksProvider);
    final library = ref.watch(libraryProvider);
    final current = ref.watch(currentTrackProvider).value;
    final audio = ref.read(audioHandlerProvider);

    final playlist = _playlist;
    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Плейлист удалён')),
      );
    }
    final tracks = _fresh(playlist);
    final total = tracks.fold<Duration>(Duration.zero, (s, t) => s + t.duration);

    return Scaffold(
      bottomNavigationBar: const MiniPlayerBar(),
      appBar: AppBar(
        backgroundColor: AppColors.appBarBackground,
        surfaceTintColor: Colors.transparent,
        title: Text(playlist.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Добавить треки',
            onPressed: () => _addTracks(playlist),
            icon: const Icon(Icons.add_rounded),
          ),
          PopupMenuButton<String>(
            color: AppColors.surfaceAlt,
            onSelected: (v) {
              switch (v) {
                case 'cover':
                  _changeCover(playlist);
                case 'cover_clear':
                  _clearCover(playlist);
                case 'rename':
                  _rename(playlist);
                case 'order':
                  setState(() => _reordering = !_reordering);
                case 'delete':
                  _delete(playlist);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'cover', child: Text('Изменить обложку')),
              if (PlaylistCover.hasCustom(playlist))
                const PopupMenuItem(value: 'cover_clear', child: Text('Убрать обложку')),
              const PopupMenuItem(value: 'rename', child: Text('Переименовать')),
              PopupMenuItem(
                value: 'order',
                child: Text(_reordering ? 'Готово' : 'Изменить порядок'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Удалить плейлист')),
            ],
          ),
        ],
      ),
      body: tracks.isEmpty
          ? Center(
              child: Entrance(
                child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('В плейлисте пока нет треков'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _addTracks(playlist),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Добавить треки'),
                  ),
                ],
              ),
              ),
            )
          : Column(
              children: [
                Entrance(
                  offsetY: 0.12,
                  child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Row(
                    children: [
                      PressScale(
                        scale: 0.95,
                        onTap: () => _changeCover(playlist),
                        child: Stack(
                          children: [
                            PlaylistCover(playlist: playlist, size: 96, radius: 16),
                            Positioned(
                              right: 4,
                              bottom: 4,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  shape: BoxShape.circle,
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.all(5),
                                  child: Icon(Icons.edit_rounded, size: 14, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${tracks.length} треков · ${formatLongDuration(total)}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                FilledButton.icon(
                                  onPressed: () => audio.setLibraryQueue(tracks),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Играть'),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filledTonal(
                                  tooltip: 'Вперемешку',
                                  onPressed: () => audio.playShuffled(tracks),
                                  icon: const Icon(Icons.shuffle_rounded),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                  duration: AppMotion.base,
                  switchInCurve: AppMotion.enter,
                  child: _reordering
                      ? ReorderableListView.builder(
                          key: const ValueKey('reorder'),
                          itemCount: playlist.tracks.length,
                          onReorder: (a, b) => _move(playlist, a, b),
                          itemBuilder: (context, i) {
                            final t = playlist.tracks[i];
                            return ListTile(
                              key: ValueKey('${t.id}#$i'),
                              leading: CoverArt(path: t.artworkPath, size: 44, radius: 8),
                              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: const Icon(Icons.drag_handle_rounded),
                            );
                          },
                        )
                      : ListView.builder(
                          key: const ValueKey('list'),
                          itemCount: tracks.length + 1,
                          itemBuilder: (context, i) {
                            if (i == tracks.length) return const SizedBox(height: 96);
                            final track = tracks[i];
                            return TrackTile(
                              index: i,
                              title: track.title,
                              artist: track.artist,
                              coverPath: track.artworkPath,
                              active: current?.id == track.id,
                              hasLyrics: library.hasLyrics(track.id),
                              onTap: () => audio.playTrack(track, contextQueue: tracks),
                              onMenu: () => showTrackActions(
                                context,
                                ref,
                                track,
                                removeLabel: 'Убрать из плейлиста',
                                onRemove: () => _removeAt(playlist, i),
                              ),
                            );
                          },
                        ),
                  ),
                ),
              ],
            ),
    );
  }
}
