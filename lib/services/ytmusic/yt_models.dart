/// Ошибка обращения к YouTube Music с понятным пользователю текстом.
class YtException implements Exception {
  YtException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Трек из YouTube Music.
class YtTrack {
  const YtTrack({
    required this.videoId,
    required this.title,
    this.artist = '',
    this.album = '',
    this.duration = Duration.zero,
    this.thumbUrl,
    this.explicit = false,
  });

  final String videoId;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final String? thumbUrl;
  final bool explicit;
}

/// Страница списка и токен следующей (`null` — это последняя страница).
class YtPage<T> {
  const YtPage(this.items, this.continuation);

  final List<T> items;
  final String? continuation;
}
