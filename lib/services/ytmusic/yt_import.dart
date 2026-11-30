import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/path_repair.dart' show safeFileName;
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../storage/storage_service.dart';
import 'yt_innertube.dart';
import 'yt_models.dart';
import 'yt_parser.dart';

/// Результат импорта плейлиста.
class YtImportResult {
  const YtImportResult({
    required this.playlist,
    required this.added,
    required this.updated,
  });

  final Playlist playlist;

  /// Новые треки в медиатеке.
  final int added;

  /// Треки, которые уже были (например, из другого плейлиста).
  final int updated;
}

/// Идентификатор трека медиатеки для видео YouTube Music.
String ytTrackId(String videoId) => 'yt:$videoId';

/// Идентификатор плейлиста медиатеки для плейлиста YouTube Music.
String ytPlaylistId(String playlistId) => 'ytpl:$playlistId';

/// Переводит трек YouTube Music в трек медиатеки. Данные уже импортированного
/// трека (текст, обложка, дата добавления) сохраняются.
Track trackFromYt(YtTrack source, {Track? existing, String? artworkPath, int? nowMs}) {
  return Track(
    id: ytTrackId(source.videoId),
    title: source.title,
    artist: source.artist.isEmpty ? unknownArtist : source.artist,
    album: source.album,
    duration: source.duration,
    explicit: source.explicit,
    ytId: source.videoId,
    localPath: existing?.localPath,
    lyricsPath: existing?.lyricsPath,
    artworkPath: artworkPath ?? existing?.artworkPath,
    addedAtMs: existing?.addedAtMs ?? nowMs ?? DateTime.now().millisecondsSinceEpoch,
  );
}

/// Импорт плейлистов YouTube Music по ссылке: треки попадают в медиатеку и
/// играют по сети, обложки сохраняются на устройстве.
class YtImportService {
  YtImportService({
    required this.tube,
    required this.dio,
    required this.library,
    required this.storage,
  });

  final YtInnerTube tube;
  final Dio dio;
  final LibraryRepository library;
  final StorageService storage;

  /// [input] — ссылка на плейлист или его идентификатор. [onProgress]
  /// получает число загруженных треков, затем сохранённых обложек.
  Future<YtImportResult> importPlaylist(
    String input, {
    void Function(String status)? onProgress,
  }) async {
    final id = parsePlaylistId(input);
    if (id == null) {
      throw YtException('Не удалось распознать ссылку на плейлист');
    }

    onProgress?.call('Загружаю список треков…');
    final remote = await tube.playlistTracks(
      id,
      onProgress: (n) => onProgress?.call('Загружено треков: $n'),
    );
    if (remote.isEmpty) {
      throw YtException(
        'В плейлисте нет треков или он закрыт. Откройте доступ по ссылке '
        'в YouTube Music и попробуйте снова',
      );
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final imported = <Track>[];
    var added = 0;
    var updated = 0;
    var covers = 0;

    for (final item in remote) {
      final existing = library.trackById(ytTrackId(item.videoId));
      String? artwork = existing?.artworkPath;
      final hasArtwork = artwork != null && artwork.isNotEmpty && File(artwork).existsSync();
      if (!hasArtwork && item.thumbUrl != null) {
        artwork = await _saveCover(item.videoId, item.thumbUrl!);
      }
      imported.add(trackFromYt(item, existing: existing, artworkPath: artwork, nowMs: nowMs));
      existing == null ? added++ : updated++;
      covers++;
      if (covers % 10 == 0) {
        onProgress?.call('Сохранено обложек: $covers из ${remote.length}');
      }
    }

    await library.saveTracks(imported);

    final playlistId = ytPlaylistId(id);
    final current = library.playlistById(playlistId);
    final title = await _playlistTitle(id) ?? current?.title ?? 'YouTube Music';
    final playlist = (current ?? Playlist(id: playlistId, title: title))
        .copyWith(title: title, tracks: imported);
    await library.savePlaylist(playlist);

    return YtImportResult(playlist: playlist, added: added, updated: updated);
  }

  /// Добавляет в медиатеку один трек из поиска: сохраняет обложку и запись.
  /// Уже добавленный трек возвращается без изменений.
  Future<Track> importTrack(YtTrack item) async {
    final existing = library.trackById(ytTrackId(item.videoId));
    if (existing != null) return existing;
    final artwork = item.thumbUrl == null
        ? null
        : await _saveCover(item.videoId, item.thumbUrl!);
    final track = trackFromYt(item, artworkPath: artwork);
    await library.saveTrack(track);
    return track;
  }

  /// Название плейлиста из первой страницы; без него плейлист получит имя по
  /// умолчанию.
  Future<String?> _playlistTitle(String id) async {
    try {
      final json = await tube.browse(browseId: 'VL$id');
      return parsePlaylistTitle(json);
    } catch (_) {
      return null;
    }
  }

  /// Скачивает миниатюру в папку обложек. Ошибка не мешает импорту: трек
  /// просто остаётся без обложки.
  Future<String?> _saveCover(String videoId, String url) async {
    try {
      final response = await dio.get<List<int>>(
        upscaleThumb(url),
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 20),
          validateStatus: (code) => code == 200,
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return null;
      final file = File(p.join(
        storage.artworkDir.path,
        '${safeFileName(ytTrackId(videoId))}.jpg',
      ));
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (error) {
      debugPrint('YtImport: обложка $videoId не сохранена: $error');
      return null;
    }
  }
}
