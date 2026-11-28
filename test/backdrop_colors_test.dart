import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/backdrop_colors.dart';

void main() {
  const red = Color(0xFFFF0000);
  const nearRed = Color(0xFFF01010);
  const blue = Color(0xFF0000FF);
  const green = Color(0xFF00FF00);

  test('похожие цвета отбрасываются, пустые пропускаются', () {
    expect(pickBackdropColors([null, red, nearRed, blue]), [red, blue]);
  });

  test('не больше max цветов', () {
    expect(pickBackdropColors([red, blue, green, const Color(0xFFFFFF00)]).length, 3);
    expect(pickBackdropColors([red, blue, green], max: 2), [red, blue]);
  });

  test('пустой ввод', () {
    expect(pickBackdropColors(const []), isEmpty);
  });

  test('colorDistance', () {
    expect(colorDistance(red, red), 0);
    expect(colorDistance(red, blue), closeTo(2, 1e-6));
  });
}
