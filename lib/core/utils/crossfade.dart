/// Правила плавного перехода между треками.
library;

/// Нужно ли гасить громкость между текущим и следующим треком.
///
/// При включённом «не затемнять альбом» переход внутри одного альбома
/// остаётся без затухания: у многих альбомов треки перетекают друг в друга.
/// Если следующий трек неизвестен (конец очереди), затухание сохраняется.
bool shouldCrossfade({
  required String album,
  required String? nextAlbum,
  required bool skipSameAlbum,
}) {
  if (!skipSameAlbum || nextAlbum == null) return true;
  final a = album.trim().toLowerCase();
  final b = nextAlbum.trim().toLowerCase();
  if (a.isEmpty || b.isEmpty) return true;
  return a != b;
}

/// Длительность нарастания громкости в начале следующего трека:
/// половина выбранного перехода, но от 0,3 до 3 секунд.
Duration fadeInDuration(Duration fade) {
  if (fade <= Duration.zero) return Duration.zero;
  final half = fade ~/ 2;
  const min = Duration(milliseconds: 300);
  const max = Duration(seconds: 3);
  if (half < min) return min;
  if (half > max) return max;
  return half;
}
