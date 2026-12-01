import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/services/ytmusic/yt_gateway.dart';

void main() {
  group('YtGateway.parseRange', () {
    test('открытый и закрытый диапазоны', () {
      expect(YtGateway.parseRange('bytes=0-'), (0, null));
      expect(YtGateway.parseRange('bytes=100-199'), (100, 199));
      expect(YtGateway.parseRange(' bytes=5-5 '), (5, 5));
    });

    test('мусор и перевёрнутый диапазон не принимаются', () {
      expect(YtGateway.parseRange(null), isNull);
      expect(YtGateway.parseRange(''), isNull);
      expect(YtGateway.parseRange('bytes=-500'), isNull);
      expect(YtGateway.parseRange('bytes=10-5'), isNull);
      expect(YtGateway.parseRange('items=0-1'), isNull);
    });
  });
}
