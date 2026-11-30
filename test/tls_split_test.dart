import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/network/bypass/tls_split.dart';

/// Минимальный ClientHello с расширением server_name (и ещё одним до него).
Uint8List clientHello(String host, {bool withSni = true}) {
  final name = utf8.encode(host);

  final extensions = BytesBuilder();
  // Расширение supported_groups, чтобы SNI не стоял первым.
  extensions.add([0x00, 0x0a, 0x00, 0x04, 0x00, 0x02, 0x00, 0x1d]);
  if (withSni) {
    final list = [
      0x00,
      (name.length >> 8) & 0xff,
      name.length & 0xff,
      ...name,
    ];
    final body = [(list.length >> 8) & 0xff, list.length & 0xff, ...list];
    extensions.add([0x00, 0x00, (body.length >> 8) & 0xff, body.length & 0xff, ...body]);
  }
  final ext = extensions.toBytes();

  final hello = BytesBuilder()
    ..add([0x03, 0x03])
    ..add(List<int>.filled(32, 7))
    ..add([0x00]) // идентификатор сессии пуст
    ..add([0x00, 0x02, 0x13, 0x01]) // один набор шифров
    ..add([0x01, 0x00]) // без сжатия
    ..add([(ext.length >> 8) & 0xff, ext.length & 0xff])
    ..add(ext);
  final h = hello.toBytes();

  final handshake = [
    0x01,
    (h.length >> 16) & 0xff,
    (h.length >> 8) & 0xff,
    h.length & 0xff,
    ...h,
  ];
  return Uint8List.fromList([
    0x16,
    0x03,
    0x01,
    (handshake.length >> 8) & 0xff,
    handshake.length & 0xff,
    ...handshake,
  ]);
}

void main() {
  group('findSni', () {
    test('находит имя хоста в ClientHello', () {
      final record = clientHello('music.youtube.com');
      final sni = findSni(record)!;
      expect(
        utf8.decode(record.sublist(sni.start, sni.start + sni.length)),
        'music.youtube.com',
      );
    });

    test('без расширения server_name возвращает null', () {
      expect(findSni(clientHello('x.com', withSni: false)), isNull);
    });

    test('оборванная и чужая запись не ломают разбор', () {
      final record = clientHello('music.youtube.com');
      expect(findSni(Uint8List.sublistView(record, 0, 20)), isNull);
      expect(findSni(Uint8List.fromList([0x17, 0x03, 0x03, 0x00, 0x02, 1, 2])), isNull);
      expect(findSni(Uint8List(0)), isNull);
    });
  });

  group('splitClientHello', () {
    test('делит запись посреди имени, а байты после склейки те же', () {
      final record = clientHello('rr1---sn-abcdef.googlevideo.com');
      final parts = splitClientHello(record);
      expect(parts.length, 2);

      // Длина каждой записи в заголовке совпадает с фактической.
      for (final part in parts) {
        expect(part[0], 0x16);
        expect(tlsRecordLength(part), part.length);
      }

      // Содержимое без заголовков совпадает с исходным.
      final joined = [...parts[0].sublist(5), ...parts[1].sublist(5)];
      expect(joined, record.sublist(5));

      // Имя хоста не помещается целиком ни в одну из записей.
      final sni = findSni(record)!;
      final host = utf8.encode('rr1---sn-abcdef.googlevideo.com');
      expect(_contains(parts[0], host), isFalse);
      expect(_contains(parts[1], host), isFalse);
      expect(sni.length, host.length);
    });

    test('без имени возвращает запись как есть', () {
      final record = clientHello('x.com', withSni: false);
      final parts = splitClientHello(record);
      expect(parts.length, 1);
      expect(parts.single, record);
    });
  });

  test('looksLikeTlsHandshake отличает TLS от HTTP', () {
    expect(looksLikeTlsHandshake(clientHello('a.b')), isTrue);
    expect(looksLikeTlsHandshake(Uint8List.fromList(utf8.encode('GET / HTTP/1.1'))), isFalse);
  });
}

bool _contains(Uint8List data, List<int> needle) {
  for (var i = 0; i + needle.length <= data.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (data[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}
