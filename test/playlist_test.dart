import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/data/models/playlist.dart';

void main() {
  test('своя обложка сохраняется в JSON и читается обратно', () {
    const playlist = Playlist(id: 'p1', title: 'Мой', coverPath: '/data/cover.jpg');
    final restored = Playlist.fromJson(playlist.toJson());
    expect(restored.coverPath, '/data/cover.jpg');
    expect(restored.title, 'Мой');
  });

  test('старый JSON без обложки читается', () {
    final restored = Playlist.fromJson({'id': 'p1', 'title': 'Старый'});
    expect(restored.coverPath, isNull);
  });

  test('copyWith: обложка сохраняется, меняется и сбрасывается', () {
    const base = Playlist(id: 'p1', title: 'A', coverPath: '/a.jpg');
    expect(base.copyWith(title: 'B').coverPath, '/a.jpg');
    expect(base.copyWith(coverPath: '/b.jpg').coverPath, '/b.jpg');
    expect(base.copyWith(clearCover: true).coverPath, isNull);
  });
}
