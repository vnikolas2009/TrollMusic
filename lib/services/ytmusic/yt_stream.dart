import 'yt_clients.dart';
import 'yt_innertube.dart';
import 'yt_models.dart';

/// Аудиоформат, выбранный из ответа `player`.
class YtFormatChoice {
  const YtFormatChoice({
    required this.url,
    required this.mimeType,
    required this.bitrate,
    this.contentLength,
  });

  final String url;
  final String mimeType;
  final int bitrate;
  final int? contentLength;
}

/// Прямая ссылка на аудио и всё, что нужно для запроса к ней.
class YtStream {
  const YtStream({
    required this.url,
    required this.mimeType,
    required this.userAgent,
    required this.expiresAt,
    this.contentLength,
    this.clientIndex = 0,
  });

  final Uri url;
  final String mimeType;
  final String userAgent;
  final DateTime expiresAt;
  final int? contentLength;

  /// Номер клиента в [YtClient.playbackOrder], выдавшего ссылку: если сервер
  /// отвергает её (403), в следующий раз берётся другой клиент.
  final int clientIndex;

  bool get fresh => DateTime.now().isBefore(expiresAt);
}

/// Выбирает аудиоформат из ответа `player`. Предпочитает AAC в MP4: он играет
/// и на iOS, и на Android. Форматы без прямой ссылки (с шифром подписи)
/// пропускаются. `null`, если видео недоступно или подходящего потока нет.
YtFormatChoice? pickAudioFormat(Map<String, dynamic> player) {
  final status = player['playabilityStatus'];
  if (status is Map && status['status'] != 'OK') return null;

  final data = player['streamingData'];
  if (data is! Map) return null;

  List<Map<String, dynamic>> formats(String key) {
    final raw = data[key];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map && item['url'] is String && (item['url'] as String).isNotEmpty)
          item.cast<String, dynamic>(),
    ];
  }

  YtFormatChoice choice(Map<String, dynamic> f) => YtFormatChoice(
        url: f['url'] as String,
        mimeType: (f['mimeType'] as String?) ?? '',
        bitrate: (f['bitrate'] as num?)?.toInt() ?? 0,
        contentLength: int.tryParse('${f['contentLength'] ?? ''}'),
      );

  final audio = [
    for (final f in formats('adaptiveFormats'))
      if (((f['mimeType'] as String?) ?? '').startsWith('audio/')) f,
  ];
  if (audio.isNotEmpty) {
    int rank(Map<String, dynamic> f) =>
        ((f['mimeType'] as String?) ?? '').startsWith('audio/mp4') ? 1 : 0;
    audio.sort((a, b) {
      final byContainer = rank(b).compareTo(rank(a));
      if (byContainer != 0) return byContainer;
      final bitrateA = (a['bitrate'] as num?)?.toInt() ?? 0;
      final bitrateB = (b['bitrate'] as num?)?.toInt() ?? 0;
      return bitrateB.compareTo(bitrateA);
    });
    return choice(audio.first);
  }

  // Запасной вариант: совмещённый поток с видео (звук в нём тоже есть).
  final muxed = formats('formats');
  return muxed.isEmpty ? null : choice(muxed.first);
}

/// Когда истекает ссылка: параметр `expire` (секунды с эпохи) или запас
/// в пять часов, минус минута на запросы.
DateTime streamExpiry(String url, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final expire = int.tryParse(Uri.tryParse(url)?.queryParameters['expire'] ?? '');
  final fallback = current.add(const Duration(hours: 5));
  if (expire == null) return fallback;
  final at = DateTime.fromMillisecondsSinceEpoch(expire * 1000);
  return at.subtract(const Duration(minutes: 1));
}

/// Получает и кеширует ссылки на аудио. Клиенты перебираются по порядку, пока
/// один из них не вернёт прямую ссылку без токенов.
class YtStreamResolver {
  YtStreamResolver({required YtInnerTube tube}) : _tube = tube;

  final YtInnerTube _tube;
  final _cache = <String, YtStream>{};
  final _inFlight = <String, Future<YtStream>>{};

  /// [avoid] — клиенты, чьи ссылки сервер уже отверг: их пропускаем.
  Future<YtStream> resolve(
    String videoId, {
    bool refresh = false,
    Set<int> avoid = const {},
  }) {
    if (avoid.isNotEmpty) return _fetch(videoId, avoid: avoid);
    if (!refresh) {
      final cached = _cache[videoId];
      if (cached != null && cached.fresh) return Future.value(cached);
    }
    return _inFlight[videoId] ??=
        _fetch(videoId).whenComplete(() => _inFlight.remove(videoId));
  }

  void invalidate(String videoId) => _cache.remove(videoId);

  Future<YtStream> _fetch(String videoId, {Set<int> avoid = const {}}) async {
    String? reason;
    Object? lastError;
    for (var index = 0; index < YtClient.playbackOrder.length; index++) {
      if (avoid.contains(index)) continue;
      final client = YtClient.playbackOrder[index];
      try {
        final json = await _tube.player(videoId, client);
        final choice = pickAudioFormat(json);
        if (choice != null) {
          final stream = YtStream(
            url: Uri.parse(choice.url),
            mimeType: choice.mimeType,
            userAgent: client.userAgent,
            expiresAt: streamExpiry(choice.url),
            contentLength: choice.contentLength,
            clientIndex: index,
          );
          _cache[videoId] = stream;
          return stream;
        }
        final status = json['playabilityStatus'];
        if (status is Map && status['reason'] is String) {
          reason ??= status['reason'] as String;
        }
      } catch (error) {
        lastError = error;
      }
    }
    if (reason != null) throw YtException(reason);
    throw YtException(
      lastError == null ? 'Не удалось получить поток' : 'Не удалось получить поток: $lastError',
    );
  }
}
