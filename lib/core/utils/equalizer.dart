/// Пресеты эквалайзера и пересчёт кривой в усиление по полосам устройства.
///
/// Кривая хранится в нормированном виде: пять точек от низких частот к
/// высоким, значение от -1 (максимальное ослабление) до 1 (максимальное
/// усиление). Так настройка не зависит от числа полос, которое отдаёт
/// конкретное устройство.
library;

const eqPointCount = 5;

/// Подписи пяти точек кривой.
const eqPointLabels = ['60 Гц', '230 Гц', '910 Гц', '3,6 кГц', '14 кГц'];

class EqPreset {
  const EqPreset(this.id, this.title, this.curve);

  final String id;
  final String title;
  final List<double> curve;
}

const eqCustomId = 'custom';

const eqPresets = <EqPreset>[
  EqPreset('flat', 'Ровный', [0, 0, 0, 0, 0]),
  EqPreset('bass', 'Бас', [0.8, 0.5, 0, 0, 0]),
  EqPreset('rock', 'Рок', [0.5, 0.3, -0.2, 0.3, 0.5]),
  EqPreset('pop', 'Поп', [-0.2, 0.2, 0.5, 0.2, -0.2]),
  EqPreset('vocal', 'Вокал', [-0.3, -0.1, 0.5, 0.4, 0]),
  EqPreset('treble', 'Верха', [-0.2, 0, 0, 0.4, 0.8]),
  EqPreset('night', 'Тихий вечер', [0.3, 0.1, -0.1, -0.2, -0.3]),
];

/// Кривая по идентификатору пресета; для своей настройки — [custom].
List<double> eqCurveFor(String presetId, List<double> custom) {
  if (presetId == eqCustomId) return normalizeEqCurve(custom);
  for (final preset in eqPresets) {
    if (preset.id == presetId) return preset.curve;
  }
  return eqPresets.first.curve;
}

/// Приводит сохранённую кривую к [eqPointCount] точкам в диапазоне -1..1.
List<double> normalizeEqCurve(List<double> raw) {
  return [
    for (var i = 0; i < eqPointCount; i++)
      (i < raw.length ? raw[i] : 0.0).clamp(-1.0, 1.0).toDouble(),
  ];
}

/// Растягивает кривую на [bands] полос линейной интерполяцией.
List<double> resampleEqCurve(List<double> curve, int bands) {
  if (bands <= 0) return const [];
  if (curve.isEmpty) return List.filled(bands, 0);
  if (bands == 1) return [curve.reduce((a, b) => a + b) / curve.length];
  final result = <double>[];
  for (var i = 0; i < bands; i++) {
    final position = i * (curve.length - 1) / (bands - 1);
    final low = position.floor();
    final high = position.ceil().clamp(0, curve.length - 1);
    final fraction = position - low;
    result.add(curve[low] + (curve[high] - curve[low]) * fraction);
  }
  return result;
}

/// Усиление каждой полосы в децибелах. [bass] (0..1) добавляет подъём
/// нижней половины полос; результат ограничен диапазоном устройства.
List<double> eqGains({
  required List<double> curve,
  required int bands,
  required double minDb,
  required double maxDb,
  double bass = 0,
}) {
  final values = resampleEqCurve(curve, bands);
  return [
    for (var i = 0; i < values.length; i++)
      _clampDb(
        _toDb(values[i], minDb, maxDb) + _bassBoost(i, values.length, bass, maxDb),
        minDb,
        maxDb,
      ),
  ];
}

double _toDb(double value, double minDb, double maxDb) =>
    value >= 0 ? value * maxDb : -value * minDb;

double _bassBoost(int band, int bands, double bass, double maxDb) {
  if (bass <= 0 || bands < 2) return 0;
  final weight = 1 - band / ((bands - 1) * 0.5);
  return weight <= 0 ? 0 : bass.clamp(0.0, 1.0) * maxDb * weight;
}

double _clampDb(double value, double minDb, double maxDb) =>
    value.clamp(minDb, maxDb).toDouble();
