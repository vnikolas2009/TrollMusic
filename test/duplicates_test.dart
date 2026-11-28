import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/duplicates.dart';
import 'package:trollmusic/data/models/track.dart';

Track t(String id, String title, String artist,
        {int seconds = 200, String? art, int? bitrate, int? added}) =>
    Track(
      id: id,
      title: title,
      artist: artist,
      duration: Duration(seconds: seconds),
      artworkPath: art,
      bitrate: bitrate,
      addedAtMs: added,
    );

void main() {
  test('normalizeForMatch убирает скобки, регистр и знаки', () {
    expect(normalizeForMatch('Song (Official Video) [HD]'), 'song');
    expect(normalizeForMatch('  Hello, World! '), 'helloworld');
    expect(normalizeForMatch('Привет-Мир'), 'приветмир');
  });

  test('findDuplicateGroups находит копии с разным оформлением', () {
    final groups = findDuplicateGroups([
      t('1', 'Song', 'Artist'),
      t('2', 'song (official video)', 'ARTIST', seconds: 201),
      t('3', 'Other', 'Artist'),
      t('4', 'Song', 'Another', seconds: 200),
    ]);
    expect(groups.length, 1);
    expect(groups.first.map((e) => e.id), ['1', '2']);
  });

  test('разная длительность не считается дублем', () {
    expect(
      findDuplicateGroups([t('1', 'Song', 'A', seconds: 200), t('2', 'Song', 'A', seconds: 260)]),
      isEmpty,
    );
  });

  test('неизвестный исполнитель совпадает с любым', () {
    final groups = findDuplicateGroups([
      t('1', 'Song', unknownArtist),
      t('2', 'Song', 'Artist'),
    ]);
    expect(groups.length, 1);
  });

  test('цепочка копий объединяется в одну группу', () {
    final groups = findDuplicateGroups([
      t('1', 'Song', 'A'),
      t('2', 'Song', 'A'),
      t('3', 'Song', 'A'),
    ]);
    expect(groups.single.length, 3);
  });

  test('pickKeeper предпочитает текст, обложку, битрейт, раннее добавление', () {
    final withLyrics = t('1', 'S', 'A');
    final withArt = t('2', 'S', 'A', art: '/a.jpg');
    final better = t('3', 'S', 'A', bitrate: 320);
    expect(pickKeeper([withArt, withLyrics], hasLyrics: (x) => x.id == '1').id, '1');
    expect(pickKeeper([better, withArt], hasLyrics: (_) => false).id, '2');
    expect(
      pickKeeper([t('4', 'S', 'A', added: 20), t('5', 'S', 'A', added: 10)], hasLyrics: (_) => false).id,
      '5',
    );
  });

  test('remapIds заменяет, убирает повторы и держит порядок', () {
    expect(remapIds(['a', 'b', 'c', 'b'], {'b': 'a', 'c': 'z'}), ['a', 'z']);
    expect(remapIds(const [], {'a': 'b'}), isEmpty);
  });
}
