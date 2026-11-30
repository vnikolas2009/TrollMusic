import 'dart:convert';

import 'yt_models.dart';

/// Разбор ответов InnerTube (YouTube Music). Структура ответов глубокая и
/// меняется, поэтому нужные блоки ищутся по имени, а не по фиксированному пути.

/// Достаёт идентификатор плейлиста из ссылки или «голого» идентификатора.
/// Понимает `?list=…`, `/browse/VL…` и сам идентификатор (с `VL` или без).
String? parsePlaylistId(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;

  var candidate = text;
  final uri = Uri.tryParse(text);
  if (uri != null && uri.hasScheme) {
    final list = uri.queryParameters['list'];
    if (list != null && list.isNotEmpty) {
      candidate = list;
    } else {
      final segments = uri.pathSegments;
      final i = segments.indexOf('browse');
      if (i < 0 || i + 1 >= segments.length) return null;
      candidate = segments[i + 1];
    }
  }

  if (candidate.startsWith('VL')) candidate = candidate.substring(2);
  return RegExp(r'^[A-Za-z0-9_-]{2,80}$').hasMatch(candidate) ? candidate : null;
}

/// «3:45» или «1:02:03» в длительность; при ошибке — ноль.
Duration parseDuration(String? text) {
  if (text == null) return Duration.zero;
  final parts = text.trim().split(':');
  if (parts.isEmpty || parts.length > 3) return Duration.zero;
  var seconds = 0;
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0) return Duration.zero;
    seconds = seconds * 60 + n;
  }
  return Duration(seconds: seconds);
}

/// Увеличивает миниатюру: в адресах googleusercontent размер задан суффиксом
/// `=w60-h60-…`, по умолчанию он слишком мал для обложки.
String upscaleThumb(String url, {int size = 600}) {
  final sized = RegExp(r'=w\d+-h\d+');
  if (sized.hasMatch(url)) return url.replaceFirst(sized, '=w$size-h$size');
  final single = RegExp(r'=s\d+');
  if (single.hasMatch(url)) return url.replaceFirst(single, '=s$size');
  return url;
}

/// Плейлисты библиотеки аккаунта («Библиотека → Плейлисты»). «Понравившиеся»
/// и «Эпизоды на потом» в список не входят: первые добавляет интерфейс,
/// вторые не содержат музыки.
YtPage<YtPlaylist> parseLibraryPlaylists(Object? json) {
  final scope = _firstScope(json, const [
    'gridRenderer',
    'gridContinuation',
    'appendContinuationItemsAction',
    'musicShelfContinuation',
  ]);

  final items = <YtPlaylist>[];
  final seen = <String>{};
  for (final renderer in _findAll(scope, 'musicTwoRowItemRenderer')) {
    final browseId = _dig(renderer, const ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    // Карточка «Новый плейлист» ведёт не на плейлист и пропускается.
    if (browseId is! String || !browseId.startsWith('VL')) continue;
    final id = browseId.substring(2);
    if (id == ytLikedPlaylistId || id == 'SE' || !seen.add(id)) continue;
    final title = _runsText(renderer['title']);
    if (title == null || title.isEmpty) continue;
    items.add(YtPlaylist(id: id, title: title, thumbUrl: _lastThumb(renderer)));
  }
  return YtPage(items, parseContinuation(scope));
}

/// Треки плейлиста (и «Понравившихся»).
YtPage<YtTrack> parsePlaylistTracks(Object? json) {
  final scope = _firstScope(json, const [
    'musicPlaylistShelfRenderer',
    'musicPlaylistShelfContinuation',
    'appendContinuationItemsAction',
    'musicShelfRenderer',
    'musicShelfContinuation',
  ]);

  final tracks = <YtTrack>[];
  for (final renderer in _findAll(scope, 'musicResponsiveListItemRenderer')) {
    final track = _trackFrom(renderer);
    if (track != null) tracks.add(track);
  }
  return YtPage(tracks, parseContinuation(scope));
}

/// Треки из результатов поиска (`search` с фильтром «Песни»). Исполнитель и
/// длительность стоят в одной строке: «Песня • Исполнитель • Альбом • 3:45».
YtPage<YtTrack> parseSearchTracks(Object? json) {
  final scope = _firstScope(json, const [
    'musicShelfRenderer',
    'musicShelfContinuation',
    'appendContinuationItemsAction',
  ]);

  final tracks = <YtTrack>[];
  final seen = <String>{};
  for (final renderer in _findAll(scope, 'musicResponsiveListItemRenderer')) {
    final track = _trackFrom(renderer, fromSearch: true);
    if (track != null && seen.add(track.videoId)) tracks.add(track);
  }
  return YtPage(tracks, parseContinuation(scope));
}

/// Название плейлиста из заголовка страницы; `null`, если заголовка нет.
String? parsePlaylistTitle(Object? json) {
  const headers = [
    'musicResponsiveHeaderRenderer',
    'musicDetailHeaderRenderer',
    'musicEditablePlaylistDetailHeaderRenderer',
    'musicImmersiveHeaderRenderer',
  ];
  for (final key in headers) {
    for (final header in _findAll(json, key)) {
      // У редактируемого плейлиста заголовок лежит на уровень глубже.
      final node = header['header'] is Map ? header['header'] : header;
      final nested = _findAll(node, 'musicResponsiveHeaderRenderer').firstOrNull ??
          _findAll(node, 'musicDetailHeaderRenderer').firstOrNull;
      final title = _runsText((nested ?? header)['title']);
      if (title != null && title.trim().isNotEmpty) return title.trim();
    }
  }
  return null;
}

/// Токен продолжения списка внутри [json]; `null`, если страниц больше нет.
String? parseContinuation(Object? json) {
  for (final data in _findAll(json, 'nextContinuationData')) {
    final token = data['continuation'];
    if (token is String && token.isNotEmpty) return token;
  }
  for (final item in _findAll(json, 'continuationItemRenderer')) {
    final token = _dig(item, const ['continuationEndpoint', 'continuationCommand', 'token']);
    if (token is String && token.isNotEmpty) return token;
  }
  return null;
}

YtTrack? _trackFrom(Map<String, dynamic> renderer, {bool fromSearch = false}) {
  var videoId = _dig(renderer, const ['playlistItemData', 'videoId']);
  videoId ??= _dig(renderer, const [
    'overlay',
    'musicItemThumbnailOverlayRenderer',
    'content',
    'musicPlayButtonRenderer',
    'playNavigationEndpoint',
    'watchEndpoint',
    'videoId',
  ]);
  if (videoId is! String || videoId.isEmpty) return null;

  final columns = renderer['flexColumns'];
  if (columns is! List || columns.isEmpty) return null;

  final title = _runsText(_dig(columns[0], const [
    'musicResponsiveListItemFlexColumnRenderer',
    'text',
  ]));
  if (title == null || title.isEmpty) return null;

  final artists = <String>[];
  var album = '';
  var runDuration = Duration.zero;
  final plainRuns = <String>[];
  for (var i = 1; i < columns.length; i++) {
    final runs = _dig(columns[i], const [
      'musicResponsiveListItemFlexColumnRenderer',
      'text',
      'runs',
    ]);
    if (runs is! List) continue;
    for (var r = 0; r < runs.length; r++) {
      final run = runs[r];
      if (run is! Map) continue;
      final text = run['text'];
      if (text is! String || text.trim().isEmpty || text.trim() == '•') continue;
      final page = _dig(run, const [
        'navigationEndpoint',
        'browseEndpoint',
        'browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig',
        'pageType',
      ]);
      if (page == 'MUSIC_PAGE_TYPE_ALBUM') {
        album = text;
      } else if (page is String &&
          (page.contains('ARTIST') || page.contains('USER_CHANNEL'))) {
        artists.add(text);
      } else if (fromSearch && RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(text.trim())) {
        // В поиске длительность идёт последним фрагментом той же строки.
        runDuration = parseDuration(text);
      } else if (i == 1) {
        plainRuns.add(text);
      } else if (i == 2 && album.isEmpty) {
        album = text;
      }
    }
  }
  // В поиске первый обычный фрагмент — тип результата («Песня», «Видео»),
  // а не исполнитель, поэтому запасной вариант там не нужен.
  if (!fromSearch && artists.isEmpty && plainRuns.isNotEmpty) {
    artists.add(plainRuns.first);
  }

  final durationText = _dig(renderer, const [
    'fixedColumns',
    0,
    'musicResponsiveListItemFixedColumnRenderer',
    'text',
    'runs',
    0,
    'text',
  ]);

  return YtTrack(
    videoId: videoId,
    title: title,
    artist: artists.join(', '),
    album: album,
    duration: durationText is String
        ? parseDuration(durationText)
        : runDuration,
    thumbUrl: _lastThumb(renderer),
    explicit: jsonEncode(renderer['badges'] ?? const []).contains('MUSIC_EXPLICIT_BADGE'),
  );
}

/// Первый найденный блок из [keys] (в порядке приоритета) или весь [json].
Object? _firstScope(Object? json, List<String> keys) {
  for (final key in keys) {
    final found = _findAll(json, key).firstOrNull;
    if (found != null) return found;
  }
  return json;
}

/// Все значения-словари по ключу [key] на любой глубине. Внутрь найденного
/// блока не заходит.
Iterable<Map<String, dynamic>> _findAll(Object? node, String key) sync* {
  if (node is Map) {
    for (final entry in node.entries) {
      final value = entry.value;
      if (entry.key == key && value is Map) {
        yield value.cast<String, dynamic>();
      } else {
        yield* _findAll(value, key);
      }
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _findAll(item, key);
    }
  }
}

/// Значение по пути из ключей и индексов; `null`, если пути нет.
Object? _dig(Object? node, List<Object> path) {
  Object? current = node;
  for (final step in path) {
    if (step is int) {
      if (current is! List || step >= current.length) return null;
      current = current[step];
    } else {
      if (current is! Map) return null;
      current = current[step];
    }
  }
  return current;
}

/// Склеенный текст из `{runs: [{text: …}]}` или `{simpleText: …}`.
String? _runsText(Object? node) {
  if (node is! Map) return null;
  final simple = node['simpleText'];
  if (simple is String) return simple;
  final runs = node['runs'];
  if (runs is! List) return null;
  final buffer = StringBuffer();
  for (final run in runs) {
    if (run is Map && run['text'] is String) buffer.write(run['text'] as String);
  }
  return buffer.toString();
}

/// Самая крупная миниатюра в блоке (список `thumbnails` идёт по возрастанию).
String? _lastThumb(Object? node) {
  for (final holder in _findAll(node, 'musicThumbnailRenderer')) {
    final thumbs = _dig(holder, const ['thumbnail', 'thumbnails']);
    if (thumbs is List && thumbs.isNotEmpty) {
      final url = _dig(thumbs.last, const ['url']);
      if (url is String && url.isNotEmpty) return url;
    }
  }
  return null;
}
