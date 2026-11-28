import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/crossfade.dart';

void main() {
  test('shouldCrossfade: обычный режим гасит всегда', () {
    expect(shouldCrossfade(album: 'A', nextAlbum: 'A', skipSameAlbum: false), isTrue);
  });

  test('shouldCrossfade: тот же альбом без затухания', () {
    expect(shouldCrossfade(album: 'Abbey Road', nextAlbum: ' abbey road ', skipSameAlbum: true), isFalse);
    expect(shouldCrossfade(album: 'A', nextAlbum: 'B', skipSameAlbum: true), isTrue);
  });

  test('shouldCrossfade: пустой альбом или нет следующего трека', () {
    expect(shouldCrossfade(album: '', nextAlbum: '', skipSameAlbum: true), isTrue);
    expect(shouldCrossfade(album: 'A', nextAlbum: null, skipSameAlbum: true), isTrue);
  });

  test('fadeInDuration', () {
    expect(fadeInDuration(Duration.zero), Duration.zero);
    expect(fadeInDuration(const Duration(seconds: 1)), const Duration(milliseconds: 500));
    expect(fadeInDuration(const Duration(milliseconds: 400)), const Duration(milliseconds: 300));
    expect(fadeInDuration(const Duration(seconds: 12)), const Duration(seconds: 3));
  });
}
