import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/quote_lines.dart';

void main() {
  test('toggleQuoteLine добавляет по порядку и снимает выбор', () {
    var s = <int>[];
    s = toggleQuoteLine(s, 5);
    s = toggleQuoteLine(s, 2);
    expect(s, [2, 5]);
    s = toggleQuoteLine(s, 5);
    expect(s, [2]);
  });

  test('toggleQuoteLine не превышает лимит', () {
    var s = <int>[];
    for (var i = 0; i < 10; i++) {
      s = toggleQuoteLine(s, i);
    }
    expect(s.length, quoteMaxLines);
    expect(s.last, quoteMaxLines - 1);
  });

  test('quoteTexts пропускает пустые и выходящие за границы', () {
    expect(quoteTexts(['a', ' ', ' b '], [0, 1, 2, 9]), ['a', 'b']);
  });
}
