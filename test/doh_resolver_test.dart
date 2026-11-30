import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/network/bypass/doh_resolver.dart';

void main() {
  group('parseDohAnswer', () {
    test('берёт только A-записи с IPv4', () {
      const body = '''
{"Status":0,"Answer":[
  {"name":"music.youtube.com","type":5,"data":"youtube-ui.l.google.com."},
  {"name":"youtube-ui.l.google.com","type":1,"data":"142.250.74.110"},
  {"name":"youtube-ui.l.google.com","type":1,"data":"142.250.74.14"},
  {"name":"youtube-ui.l.google.com","type":28,"data":"2a00:1450::200e"}
]}''';
      expect(parseDohAnswer(body), ['142.250.74.110', '142.250.74.14']);
    });

    test('пустой, битый и неожиданный ответ даёт пустой список', () {
      expect(parseDohAnswer('{"Status":3}'), isEmpty);
      expect(parseDohAnswer('не json'), isEmpty);
      expect(parseDohAnswer('[]'), isEmpty);
      expect(parseDohAnswer('{"Answer":[{"type":1,"data":"999.1.1.1"}]}'), isEmpty);
    });
  });
}
