import 'dart:typed_data';

/// Разбор первой TLS-записи (ClientHello) и её разбиение внутри имени хоста.
///
/// Часть систем DPI ищет имя сервера (SNI) только в первом сегменте или в
/// первой TLS-записи соединения. Если разрезать ClientHello на две записи
/// посреди имени хоста, такой фильтр его не находит, а сервер собирает
/// сообщение обратно (RFC 8446, §5.1 разрешает дробить рукопожатие).

const _handshakeRecord = 0x16;
const _clientHello = 0x01;
const _serverNameExtension = 0x0000;
const _recordHeaderLength = 5;

/// Положение имени хоста внутри TLS-записи.
typedef SniSpan = ({int start, int length});

/// Принадлежат ли начальные байты [data] записи рукопожатия TLS.
bool looksLikeTlsHandshake(Uint8List data) =>
    data.length >= 3 && data[0] == _handshakeRecord && data[1] == 0x03;

/// Полная длина TLS-записи (заголовок и тело) или `null`, пока не пришли
/// первые пять байт.
int? tlsRecordLength(Uint8List data) {
  if (data.length < _recordHeaderLength) return null;
  return _recordHeaderLength + ((data[3] << 8) | data[4]);
}

/// Находит имя хоста (SNI) в записи с ClientHello. `null`, если запись другая,
/// оборвана или расширения server_name в ней нет.
SniSpan? findSni(Uint8List record) {
  if (!looksLikeTlsHandshake(record)) return null;
  final recordLength = tlsRecordLength(record);
  if (recordLength == null || record.length < recordLength) return null;
  final end = recordLength;

  // Заголовок записи (5) + заголовок рукопожатия (4).
  if (end < 9 || record[5] != _clientHello) return null;

  // Версия (2) и случайные байты (32).
  var pos = 9 + 2 + 32;

  // Идентификатор сессии.
  if (pos + 1 > end) return null;
  pos += 1 + record[pos];

  // Набор шифров.
  if (pos + 2 > end) return null;
  pos += 2 + ((record[pos] << 8) | record[pos + 1]);

  // Методы сжатия.
  if (pos + 1 > end) return null;
  pos += 1 + record[pos];

  // Расширения.
  if (pos + 2 > end) return null;
  final extensionsEnd = pos + 2 + ((record[pos] << 8) | record[pos + 1]);
  pos += 2;
  final limit = extensionsEnd < end ? extensionsEnd : end;

  while (pos + 4 <= limit) {
    final type = (record[pos] << 8) | record[pos + 1];
    final length = (record[pos + 2] << 8) | record[pos + 3];
    final body = pos + 4;
    if (type == _serverNameExtension) {
      // Список имён (2) + тип имени (1) + длина имени (2) + имя.
      if (body + 5 > limit) return null;
      final nameLength = (record[body + 3] << 8) | record[body + 4];
      final nameStart = body + 5;
      if (nameLength == 0 || nameStart + nameLength > limit) return null;
      return (start: nameStart, length: nameLength);
    }
    pos = body + length;
  }
  return null;
}

/// Делит запись с ClientHello на две TLS-записи посреди имени хоста.
/// Если имя найти не удалось, возвращает исходную запись целиком.
List<Uint8List> splitClientHello(Uint8List record) {
  final sni = findSni(record);
  if (sni == null || sni.length < 2) return [record];

  final recordLength = tlsRecordLength(record)!;
  final payloadLength = recordLength - _recordHeaderLength;
  final cut = sni.start + sni.length ~/ 2 - _recordHeaderLength;
  if (cut <= 0 || cut >= payloadLength) return [record];

  Uint8List part(int from, int to) {
    final length = to - from;
    final out = Uint8List(_recordHeaderLength + length);
    out[0] = record[0];
    out[1] = record[1];
    out[2] = record[2];
    out[3] = (length >> 8) & 0xff;
    out[4] = length & 0xff;
    out.setRange(
      _recordHeaderLength,
      _recordHeaderLength + length,
      record,
      _recordHeaderLength + from,
    );
    return out;
  }

  return [part(0, cut), part(cut, payloadLength)];
}
