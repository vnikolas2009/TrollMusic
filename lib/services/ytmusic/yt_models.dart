/// Ошибка обращения к YouTube Music с понятным пользователю текстом.
class YtException implements Exception {
  YtException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Сеанс аккаунта недействителен: cookie устарели или выход выполнен
/// на другом устройстве. Нужно войти заново.
class YtAuthExpired extends YtException {
  YtAuthExpired()
      : super('Сеанс YouTube Music истёк. Выйдите и войдите в аккаунт заново');
}

/// Плейлист из библиотеки аккаунта.
class YtPlaylist {
  const YtPlaylist({required this.id, required this.title, this.thumbUrl});

  /// Идентификатор без префикса `VL`.
  final String id;
  final String title;
  final String? thumbUrl;
}

/// Идентификатор плейлиста «Понравившиеся» (browseId `VLLM`).
const ytLikedPlaylistId = 'LM';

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
