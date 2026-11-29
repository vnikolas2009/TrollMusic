/// Чтение и запись текстовых тегов ID3v2 в начале MP3-файла.
///
/// Меняются только название, исполнитель, альбом, год и жанр. Остальные
/// кадры (обложка, текст песни и прочее) копируются как есть. Теги с
/// «рассинхронизацией», расширенным заголовком или футером не трогаем:
/// [rewriteId3] вернёт `null`, и файл останется нетронутым.
library;

import 'dart:convert';
import 'dart:typed_data';

class Id3Fields {
  const Id3Fields({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.year = '',
    this.genre = '',
  });

  final String title;
  final String artist;
  final String album;
  final String year;
  final String genre;
}

const _frameIds = {
  'title': 'TIT2',
  'artist': 'TPE1',
  'album': 'TALB',
  'year': 'TYER',
  'genre': 'TCON',
};

/// Кадры, которые заменяются целиком (включая год v2.4).
const _managed = {'TIT2', 'TPE1', 'TALB', 'TYER', 'TDRC', 'TCON'};

class _Header {
  const _Header(this.version, this.flags, this.size);
  final int version;
  final int flags;
  final int size;
}

int _synchsafe(Uint8List b, int o) =>
    ((b[o] & 0x7f) << 21) | ((b[o + 1] & 0x7f) << 14) | ((b[o + 2] & 0x7f) << 7) | (b[o + 3] & 0x7f);

int _plain(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

_Header? _readHeader(Uint8List bytes) {
  if (bytes.length < 10) return null;
  if (bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) return null;
  final version = bytes[3];
  if (version != 3 && version != 4) return null;
  for (var i = 6; i < 10; i++) {
    if (bytes[i] & 0x80 != 0) return null;
  }
  final size = _synchsafe(bytes, 6);
  if (10 + size > bytes.length) return null;
  return _Header(version, bytes[5], size);
}

class _Frame {
  const _Frame(this.id, this.raw, this.body);
  final String id;
  final Uint8List raw;
  final Uint8List body;
}

List<_Frame>? _readFrames(Uint8List bytes, _Header header) {
  final frames = <_Frame>[];
  var offset = 10;
  final end = 10 + header.size;
  while (offset + 10 <= end) {
    if (bytes[offset] == 0) break; // начало заполнения
    final id = latin1.decode(bytes.sublist(offset, offset + 4), allowInvalid: true);
    final size = header.version == 4 ? _synchsafe(bytes, offset + 4) : _plain(bytes, offset + 4);
    final flags = (bytes[offset + 8] << 8) | bytes[offset + 9];
    // Сжатие, шифрование и рассинхронизация внутри кадра не поддерживаются.
    final unsupported = header.version == 4 ? flags & 0x000f != 0 : flags & 0x00e0 != 0;
    final frameEnd = offset + 10 + size;
    if (size < 0 || frameEnd > end) return null;
    if (unsupported && _managed.contains(id)) return null;
    frames.add(_Frame(
      id,
      bytes.sublist(offset, frameEnd),
      bytes.sublist(offset + 10, frameEnd),
    ));
    offset = frameEnd;
  }
  return frames;
}

String _decodeText(Uint8List body) {
  if (body.isEmpty) return '';
  final encoding = body[0];
  final data = body.sublist(1);
  String text;
  switch (encoding) {
    case 1:
    case 2:
      text = _decodeUtf16(data, forceBigEndian: encoding == 2);
    case 3:
      text = utf8.decode(data, allowMalformed: true);
    default:
      text = latin1.decode(data, allowInvalid: true);
  }
  // Несколько значений разделены нулём; берём первое.
  final zero = text.indexOf('\u0000');
  return (zero >= 0 ? text.substring(0, zero) : text).trim();
}

String _decodeUtf16(Uint8List data, {bool forceBigEndian = false}) {
  var little = false;
  var start = 0;
  if (!forceBigEndian && data.length >= 2) {
    if (data[0] == 0xff && data[1] == 0xfe) {
      little = true;
      start = 2;
    } else if (data[0] == 0xfe && data[1] == 0xff) {
      start = 2;
    }
  } else if (data.length >= 2 && data[0] == 0xfe && data[1] == 0xff) {
    start = 2;
  }
  final units = <int>[];
  for (var i = start; i + 1 < data.length; i += 2) {
    units.add(little ? data[i] | (data[i + 1] << 8) : (data[i] << 8) | data[i + 1]);
  }
  return String.fromCharCodes(units);
}

/// Теги из начала файла; пустые строки, если ID3v2 нет или он не читается.
Id3Fields readId3(Uint8List bytes) {
  final header = _readHeader(bytes);
  if (header == null) return const Id3Fields();
  final frames = _readFrames(bytes, header);
  if (frames == null) return const Id3Fields();
  String text(String id) {
    for (final f in frames) {
      if (f.id == id) return _decodeText(f.body);
    }
    return '';
  }

  var year = text('TYER');
  if (year.isEmpty) {
    final date = text('TDRC');
    year = date.length >= 4 ? date.substring(0, 4) : date;
  }
  return Id3Fields(
    title: text('TIT2'),
    artist: text('TPE1'),
    album: text('TALB'),
    year: year,
    genre: text('TCON'),
  );
}

void _putSynchsafe(BytesBuilder out, int value) {
  out.add([
    (value >> 21) & 0x7f,
    (value >> 14) & 0x7f,
    (value >> 7) & 0x7f,
    value & 0x7f,
  ]);
}

void _putPlain(BytesBuilder out, int value) {
  out.add([(value >> 24) & 0xff, (value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff]);
}

Uint8List _textFrame(String id, String value, int version) {
  final body = BytesBuilder();
  if (version == 4) {
    body.addByte(3);
    body.add(utf8.encode(value));
  } else {
    body.addByte(1);
    body.add([0xff, 0xfe]);
    for (final unit in value.codeUnits) {
      body.add([unit & 0xff, (unit >> 8) & 0xff]);
    }
  }
  final out = BytesBuilder();
  out.add(latin1.encode(id));
  version == 4 ? _putSynchsafe(out, body.length) : _putPlain(out, body.length);
  out.add([0, 0]);
  out.add(body.toBytes());
  return out.toBytes();
}

/// Возвращает файл с новыми тегами или `null`, если тег менять нельзя.
/// Пустое значение удаляет соответствующий кадр. У файла без ID3v2
/// создаётся новый тег версии 2.4.
Uint8List? rewriteId3(Uint8List file, Id3Fields fields) {
  final header = _readHeader(file);
  var version = 4;
  var kept = <_Frame>[];
  var audioStart = 0;

  if (header != null) {
    // 0x80 рассинхронизация, 0x40 расширенный заголовок, 0x10 футер (v2.4).
    if (header.flags & 0xc0 != 0 || (header.version == 4 && header.flags & 0x10 != 0)) {
      return null;
    }
    final frames = _readFrames(file, header);
    if (frames == null) return null;
    version = header.version;
    kept = [for (final f in frames) if (!_managed.contains(f.id)) f];
    audioStart = 10 + header.size;
  } else if (file.length >= 3 && file[0] == 0x49 && file[1] == 0x44 && file[2] == 0x33) {
    return null; // ID3 есть, но версия или структура неизвестны
  }

  final values = {
    _frameIds['title']!: fields.title,
    _frameIds['artist']!: fields.artist,
    _frameIds['album']!: fields.album,
    _frameIds['year']!: fields.year,
    _frameIds['genre']!: fields.genre,
  };

  final frames = BytesBuilder();
  for (final entry in values.entries) {
    final value = entry.value.trim();
    if (value.isEmpty) continue;
    // В v2.4 год хранится в TDRC.
    final id = entry.key == 'TYER' && version == 4 ? 'TDRC' : entry.key;
    frames.add(_textFrame(id, value, version));
  }
  for (final frame in kept) {
    frames.add(frame.raw);
  }

  final out = BytesBuilder();
  out.add([0x49, 0x44, 0x33, version, 0, 0]);
  _putSynchsafe(out, frames.length);
  out.add(frames.toBytes());
  out.add(Uint8List.sublistView(file, audioStart));
  return out.toBytes();
}
