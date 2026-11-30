import 'dart:convert';

import 'package:dio/dio.dart';

import 'yt_auth.dart';
import 'yt_clients.dart';
import 'yt_models.dart';
import 'yt_parser.dart';

/// Клиент InnerTube: плейлисты (`browse`) и ответы `player` для получения
/// аудиопотока. Запросы идут через переданный [Dio], то есть через обход
/// блокировок, если он включён. Если в [auth] есть сеанс, `browse` уходит от
/// имени аккаунта (личные плейлисты, «Понравившиеся»); `player` всегда без
/// входа: аудио берётся клиентами, которым аккаунт не нужен.
class YtInnerTube {
  YtInnerTube({required Dio dio, this.hl, this.gl, this.auth}) : _dio = dio;

  final Dio _dio;
  final YtAuth? auth;

  /// Язык и регион контента из системных настроек; пусто — YouTube выберет сам.
  final String? hl;
  final String? gl;

  String? _visitorData;

  String? get _acceptLanguage {
    final lang = hl;
    if (lang == null || lang.isEmpty) return null;
    final region = gl;
    return region == null || region.isEmpty ? lang : '$lang-$region,$lang';
  }

  Future<Map<String, dynamic>> _post(
    String url,
    YtClient client,
    Map<String, dynamic> body, {
    Map<String, String> authHeaders = const {},
  }) async {
    final authenticated = authHeaders.isNotEmpty;
    final Response<String> response;
    try {
      response = await _dio.post<String>(
        url,
        data: jsonEncode(body),
        options: Options(
          headers: {
            // Идентификатор посетителя привязан к анонимному сеансу и
            // не должен ехать вместе с cookie аккаунта.
            ...client.headers(
              acceptLanguage: _acceptLanguage,
              visitorData: authenticated ? null : _visitorData,
            ),
            ...authHeaders,
            'content-type': 'application/json',
          },
          responseType: ResponseType.plain,
        ),
      );
    } on DioException catch (e) {
      throw YtException('Нет связи с YouTube Music: ${e.message ?? e.type.name}');
    }
    final status = response.statusCode ?? 0;
    if (authenticated && (status == 401 || status == 403)) throw YtAuthExpired();
    if (status != 200) throw YtException('YouTube Music ответил кодом $status');

    final decoded = jsonDecode(response.data ?? '{}');
    if (decoded is! Map) throw YtException('Неожиданный ответ YouTube Music');
    final json = decoded.cast<String, dynamic>();

    final context = json['responseContext'];
    if (!authenticated && context is Map && context['visitorData'] is String) {
      _visitorData = context['visitorData'] as String;
    }
    return json;
  }

  Map<String, dynamic> _context(YtClient client, {bool authenticated = false}) => {
        'client': client.toContextClient(
          hl: hl,
          gl: gl,
          visitorData: authenticated ? null : _visitorData,
        ),
      };

  /// Страница `browse`: первая по [browseId] или следующая по [continuation].
  /// При наличии сеанса запрос подписывается от имени аккаунта.
  Future<Map<String, dynamic>> browse({String? browseId, String? continuation}) {
    const client = YtClient.webRemix;
    final authHeaders = auth?.headers() ?? const <String, String>{};
    return _post(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      client,
      {
        'context': _context(client, authenticated: authHeaders.isNotEmpty),
        if (continuation != null) 'continuation': continuation else 'browseId': browseId,
      },
      authHeaders: authHeaders,
    );
  }

  /// Фильтр поиска «Песни» (параметр `params` запроса `search`).
  static const _songsFilter = 'EgWKAQIIAWoKEAkQBRAKEAMQBA==';

  /// Страница результатов поиска песен: первая по [query] или следующая по
  /// [continuation]. С сеансом запрос идёт от имени аккаунта, как и `browse`.
  Future<YtPage<YtTrack>> searchSongs(String query, {String? continuation}) async {
    const client = YtClient.webRemix;
    final authHeaders = auth?.headers() ?? const <String, String>{};
    final json = await _post(
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
      client,
      {
        'context': _context(client, authenticated: authHeaders.isNotEmpty),
        if (continuation != null)
          'continuation': continuation
        else ...{'query': query, 'params': _songsFilter},
      },
      authHeaders: authHeaders,
    );
    return parseSearchTracks(json);
  }

  /// Плейлисты библиотеки аккаунта. Нужен вход; без него бросает [YtException].
  Future<List<YtPlaylist>> libraryPlaylists({int maxPages = 30}) async {
    if (auth?.signedIn != true) {
      throw YtException('Войдите в аккаунт YouTube Music');
    }
    final playlists = <YtPlaylist>[];
    final seen = <String>{};
    String? continuation;
    for (var page = 0; page < maxPages; page++) {
      final json = continuation == null
          ? await browse(browseId: 'FEmusic_liked_playlists')
          : await browse(continuation: continuation);
      final parsed = parseLibraryPlaylists(json);
      for (final playlist in parsed.items) {
        if (seen.add(playlist.id)) playlists.add(playlist);
      }
      continuation = parsed.continuation;
      if (continuation == null) break;
    }
    return playlists;
  }

  /// Ответ `player` выбранного клиента для [videoId].
  Future<Map<String, dynamic>> player(String videoId, YtClient client) {
    final base = client.musicEndpoint
        ? 'https://music.youtube.com/youtubei/v1/player'
        : 'https://www.youtube.com/youtubei/v1/player';
    return _post('$base?prettyPrint=false', client, {
      'context': _context(client),
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
      if (!client.musicEndpoint) 'videoCheckOk': true,
    });
  }

  /// Все треки публичного плейлиста. [onProgress] получает число загруженных.
  Future<List<YtTrack>> playlistTracks(
    String playlistId, {
    int maxPages = 80,
    void Function(int loaded)? onProgress,
  }) async {
    final tracks = <YtTrack>[];
    final seen = <String>{};
    String? continuation;
    for (var page = 0; page < maxPages; page++) {
      final json = continuation == null
          ? await browse(browseId: 'VL$playlistId')
          : await browse(continuation: continuation);
      final parsed = parsePlaylistTracks(json);
      for (final track in parsed.items) {
        if (seen.add(track.videoId)) tracks.add(track);
      }
      onProgress?.call(tracks.length);
      continuation = parsed.continuation;
      if (continuation == null) break;
    }
    return tracks;
  }
}
