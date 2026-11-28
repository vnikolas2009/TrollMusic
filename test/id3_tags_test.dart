import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/id3_tags.dart';

Uint8List _audio() => Uint8List.fromList([0xff, 0xfb, 0x90, 0x00, 1, 2, 3, 4, 5, 6]);

Uint8List _frame23(String id, List<int> body) {
  final out = BytesBuilder()
    ..add(latin1.encode(id))
    ..add([(body.length >> 24) & 0xff, (body.length >> 16) & 0xff, (body.length >> 8) & 0xff, body.length & 0xff])
    ..add([0, 0])
    ..add(body);
  return out.toBytes();
}

Uint8List _tag23(List<Uint8List> frames, Uint8List audio) {
  final body = BytesBuilder();
  for (final f in frames) {
    body.add(f);
  }
  final n = body.length;
  final out = BytesBuilder()
    ..add([0x49, 0x44, 0x33, 3, 0, 0])
    ..add([(n >> 21) & 0x7f, (n >> 14) & 0x7f, (n >> 7) & 0x7f, n & 0x7f])
    ..add(body.toBytes())
    ..add(audio);
  return out.toBytes();
}

void main() {
  const fields = Id3Fields(
    title: 'Привет',
    artist: 'Артист',
    album: 'Альбом',
    year: '2021',
    genre: 'Rock',
  );

  test('файл без тега получает ID3v2.4, аудио не меняется', () {
    final audio = _audio();
    final result = rewriteId3(audio, fields)!;
    expect(result.sublist(0, 4), [0x49, 0x44, 0x33, 4]);
    expect(result.sublist(result.length - audio.length), audio);
    final back = readId3(result);
    expect(back.title, 'Привет');
    expect(back.artist, 'Артист');
    expect(back.album, 'Альбом');
    expect(back.year, '2021');
    expect(back.genre, 'Rock');
  });

  test('v2.3: чужие кадры сохраняются, управляемые заменяются', () {
    final apic = _frame23('APIC', [0, 1, 2, 3, 4, 5]);
    final oldTitle = _frame23('TIT2', [0, 0x4f, 0x6c, 0x64]); // «Old»
    final audio = _audio();
    final file = _tag23([oldTitle, apic], audio);
    expect(readId3(file).title, 'Old');

    final result = rewriteId3(file, fields)!;
    expect(result[3], 3);
    final back = readId3(result);
    expect(back.title, 'Привет');
    expect(back.year, '2021');
    // Кадр обложки остался байт в байт.
    final text = latin1.decode(result, allowInvalid: true);
    expect(text.contains('APIC'), isTrue);
    expect(result.sublist(result.length - audio.length), audio);
    expect(Uint8List.sublistView(result).toList().join(',').contains(apic.join(',')), isTrue);
  });

  test('пустое значение удаляет кадр', () {
    final result = rewriteId3(_audio(), const Id3Fields(title: 'X'))!;
    final back = readId3(result);
    expect(back.title, 'X');
    expect(back.artist, '');
    expect(back.year, '');
  });

  test('теги с рассинхронизацией не трогаются', () {
    final file = Uint8List.fromList([0x49, 0x44, 0x33, 3, 0, 0x80, 0, 0, 0, 0, ..._audio()]);
    expect(rewriteId3(file, fields), isNull);
  });

  test('неизвестная версия ID3 не трогается', () {
    final file = Uint8List.fromList([0x49, 0x44, 0x33, 2, 0, 0, 0, 0, 0, 0, ..._audio()]);
    expect(rewriteId3(file, fields), isNull);
  });

  test('readId3 на обычных данных возвращает пустые поля', () {
    expect(readId3(_audio()).title, '');
    expect(readId3(Uint8List(0)).title, '');
  });
}
