import 'dart:ui' show Color;

/// Выбирает до [max] заметно различающихся цветов из палитры обложки
/// для живого фона. Пустые значения пропускаются, порядок сохраняется.
List<Color> pickBackdropColors(
  Iterable<Color?> candidates, {
  int max = 3,
  double minDistance = 0.25,
}) {
  final picked = <Color>[];
  for (final candidate in candidates) {
    if (candidate == null) continue;
    final distinct = picked.every((c) => colorDistance(c, candidate) >= minDistance);
    if (distinct) picked.add(candidate);
    if (picked.length >= max) break;
  }
  return picked;
}

/// Сумма разностей каналов, 0..3.
double colorDistance(Color a, Color b) =>
    (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
