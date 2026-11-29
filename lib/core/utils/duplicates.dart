/// Поиск одинаковых треков в медиатеке и выбор того, который оставить.
library;

import '../../data/models/track.dart';

final _brackets = RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]');
final _noise = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Название или исполнитель в сравнимом виде: без скобок, регистра и знаков.
String normalizeForMatch(String value) {
  return value.toLowerCase().replaceAll(_brackets, ' ').replaceAll(_noise, '');
}

bool _artistsMatch(String a, String b) {
  final x = a == unknownArtist ? '' : normalizeForMatch(a);
  final y = b == unknownArtist ? '' : normalizeForMatch(b);
  // Неизвестный исполнитель совпадает с любым.
  return x.isEmpty || y.isEmpty || x == y;
}

bool _durationsMatch(Duration a, Duration b, Duration tolerance) {
  if (a == Duration.zero || b == Duration.zero) return true;
  return (a - b).abs() <= tolerance;
}

/// Группы из двух и более треков, которые считаются одной записью:
/// совпадают название и исполнитель, длительность различается не более чем
/// на [tolerance]. Группы и треки в них идут в порядке библиотеки.
List<List<Track>> findDuplicateGroups(
  List<Track> tracks, {
  Duration tolerance = const Duration(seconds: 3),
}) {
  final buckets = <String, List<int>>{};
  for (var i = 0; i < tracks.length; i++) {
    final key = normalizeForMatch(tracks[i].title);
    if (key.isEmpty) continue;
    buckets.putIfAbsent(key, () => []).add(i);
  }

  final parent = List<int>.generate(tracks.length, (i) => i);
  int find(int x) {
    while (parent[x] != x) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }

  for (final indexes in buckets.values) {
    for (var a = 0; a < indexes.length; a++) {
      for (var b = a + 1; b < indexes.length; b++) {
        final x = tracks[indexes[a]];
        final y = tracks[indexes[b]];
        if (_artistsMatch(x.artist, y.artist) &&
            _durationsMatch(x.duration, y.duration, tolerance)) {
          parent[find(indexes[b])] = find(indexes[a]);
        }
      }
    }
  }

  final groups = <int, List<Track>>{};
  for (var i = 0; i < tracks.length; i++) {
    groups.putIfAbsent(find(i), () => []).add(tracks[i]);
  }
  return [
    for (final group in groups.values)
      if (group.length > 1) group,
  ];
}

/// Какой трек из группы оставить: с текстом и обложкой, затем с большим
/// битрейтом, затем добавленный раньше.
Track pickKeeper(List<Track> group, {required bool Function(Track) hasLyrics}) {
  int score(Track t) =>
      (hasLyrics(t) ? 4000000 : 0) +
      ((t.artworkPath ?? '').isNotEmpty ? 2000000 : 0) +
      ((t.bitrate ?? 0).clamp(0, 999999) as int);
  final sorted = [...group]..sort((a, b) {
      final byScore = score(b).compareTo(score(a));
      if (byScore != 0) return byScore;
      return (a.addedAtMs ?? 1 << 62).compareTo(b.addedAtMs ?? 1 << 62);
    });
  return sorted.first;
}

/// Состав списка идентификаторов после слияния: удалённые id заменяются на
/// оставленные, повторы убираются, порядок сохраняется.
List<String> remapIds(List<String> ids, Map<String, String> replacements) {
  final seen = <String>{};
  final result = <String>[];
  for (final id in ids) {
    final mapped = replacements[id] ?? id;
    if (seen.add(mapped)) result.add(mapped);
  }
  return result;
}
