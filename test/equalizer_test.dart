import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/equalizer.dart';

void main() {
  test('resampleEqCurve сохраняет края и растягивает кривую', () {
    final r = resampleEqCurve([0, 1], 5);
    expect(r, [0, 0.25, 0.5, 0.75, 1]);
    expect(resampleEqCurve([0.5, -0.5, 0.2, 0, 1], 5), [0.5, -0.5, 0.2, 0, 1]);
    expect(resampleEqCurve([0.2, 0.4], 1), [closeTo(0.3, 1e-9)]);
    expect(resampleEqCurve(const [], 3), [0, 0, 0]);
    expect(resampleEqCurve([1, 2], 0), isEmpty);
  });

  test('normalizeEqCurve дополняет и ограничивает значения', () {
    expect(normalizeEqCurve([2, -3]), [1, -1, 0, 0, 0]);
    expect(normalizeEqCurve(const []).length, eqPointCount);
  });

  test('eqGains переводит кривую в децибелы устройства', () {
    final gains = eqGains(
      curve: [1, 0, 0, 0, -1],
      bands: 5,
      minDb: -15,
      maxDb: 10,
    );
    expect(gains, [10, 0, 0, 0, -15]);
  });

  test('бас поднимает только нижние полосы и не выходит за предел', () {
    final flat = eqGains(curve: [0, 0, 0, 0, 0], bands: 5, minDb: -15, maxDb: 10, bass: 1);
    expect(flat.first, 10);
    expect(flat[1], greaterThan(0));
    expect(flat[2], 0);
    expect(flat.last, 0);
    final loud = eqGains(curve: [1, 1, 1, 1, 1], bands: 5, minDb: -15, maxDb: 10, bass: 1);
    expect(loud.every((g) => g <= 10), isTrue);
  });

  test('eqCurveFor: пресет, своя кривая и неизвестный id', () {
    expect(eqCurveFor('bass', const []).first, greaterThan(0));
    expect(eqCurveFor(eqCustomId, [0.1, 0.2, 0.3, 0.4, 0.5]), [0.1, 0.2, 0.3, 0.4, 0.5]);
    expect(eqCurveFor('нет такого', const []), eqPresets.first.curve);
    for (final p in eqPresets) {
      expect(p.curve.length, eqPointCount);
    }
  });
}
