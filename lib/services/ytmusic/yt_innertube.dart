import 'dart:convert';

import 'package:dio/dio.dart';

import 'yt_clients.dart';
import 'yt_models.dart';
import 'yt_parser.dart';

/// Клиент InnerTube без входа в аккаунт: публичные плейлисты и ответы
/// `player` для получения аудиопотока. Запросы идут через переданный [Dio],
/// то есть через обход блокировок, если он включён.
class YtInnerTube {
  YtInnerTube({required Dio dio, this.hl, this.gl}) : _dio = dio;

  final Dio _dio;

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
    Map<String, dynamic> body,
  ) async {
    final Response<String> response;
    try {
      response = await _dio.post<String>(
        url,
        data: jsonEncode(body),
        options: Options(
          headers: {
            ...client.headers(acceptLanguage: _acceptLanguage, visitorData: _visitorData),
            'content-type': 'application/json',
          },
          responseType: ResponseType.plain,
        ),
      );
    } on DioException catch (e) {
      throw YtException('Нет связи с YouTube Music: ${e.message ?? e.type.name}');
    }
    final status = response.statusCode ?? 0;
    if (status != 200) throw YtException('YouTube Music ответил кодом $status');

    final decoded = jsonDecode(response.data ?? '{}');
    if (decoded is! Map) throw YtException('Неожиданный ответ YouTube Music');
    final json = decoded.cast<String, dynamic>();

    final context = json['responseContext'];
    if (context is Map && context['visitorData'] is String) {
      _visitorData = context['visitorData'] as String;
    }
    return json;
  }

  Map<String, dynamic> _context(YtClient client) => {
        'client': client.toContextClient(hl: hl, gl: gl, visitorData: _visitorData),
      };

  /// Страница `browse`: первая по [browseId] или следующая по [continuation].
  Future<Map<String, dynamic>> browse({String? browseId, String? continuation}) {
    const client = YtClient.webRemix;
    return _post(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      client,
      {
        'context': _context(client),
        if (continuation != null) 'continuation': continuation else 'browseId': browseId,
      },
    );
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
