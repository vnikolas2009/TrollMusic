import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/data/models/track.dart';
import 'package:trollmusic/services/ytmusic/yt_import.dart';
import 'package:trollmusic/services/ytmusic/yt_models.dart';
import 'package:trollmusic/services/ytmusic/yt_stream.dart';

Map<String, dynamic> _format(String mime, int bitrate, {String? url, bool cipher = false}) => {
      'mimeType': mime,
      'bitrate': bitrate,
      if (!cipher) 'url': url ?? 'https://rr1.googlevideo.com/videoplayback?id=$bitrate',
      if (cipher) 'signatureCipher': 's=abc&url=https%3A%2F%2Fexample.com',
      'contentLength': '1000',
    };

void main() {
  group('pickAudioFormat', () {
    test('предпочитает AAC в MP4 и выбирает больший битрейт', () {
      final choice = pickAudioFormat({
        'playabilityStatus': {'status': 'OK'},
        'streamingData': {
          'adaptiveFormats': [
            _format('video/mp4; codecs="avc1"', 900000),
            _format('audio/webm; codecs="opus"', 160000),
            _format('audio/mp4; codecs="mp4a.40.2"', 48000),
            _format('audio/mp4; codecs="mp4a.40.2"', 128000),
          ],
        },
      })!;
      expect(choice.mimeType, startsWith('audio/mp4'));
      expect(choice.bitrate, 128000);
      expect(choice.contentLength, 1000);
    });

    test('без MP4 берёт лучший из остальных аудиоформатов', () {
      final choice = pickAudioFormat({
        'streamingData': {
          'adaptiveFormats': [
            _format('audio/webm; codecs="opus"', 50000),
            _format('audio/webm; codecs="opus"', 160000),
          ],
        },
      })!;
      expect(choice.bitrate, 160000);
    });

    test('форматы с шифром подписи пропускаются', () {
      expect(
        pickAudioFormat({
          'streamingData': {
            'adaptiveFormats': [_format('audio/mp4', 128000, cipher: true)],
          },
        }),
        isNull,
      );
    });

    test('недоступное видео и пустой ответ дают null', () {
      expect(
        pickAudioFormat({
          'playabilityStatus': {'status': 'LOGIN_REQUIRED', 'reason': 'Войдите'},
          'streamingData': {
            'adaptiveFormats': [_format('audio/mp4', 128000)],
          },
        }),
        isNull,
      );
      expect(pickAudioFormat(<String, dynamic>{}), isNull);
    });

    test('запасной вариант — совмещённый поток', () {
      final choice = pickAudioFormat({
        'streamingData': {
          'formats': [_format('video/mp4; codecs="avc1, mp4a"', 300000)],
        },
      })!;
      expect(choice.bitrate, 300000);
    });
  });

  group('streamExpiry', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);

    test('берёт срок из параметра expire с запасом в минуту', () {
      final at = streamExpiry('https://x.googlevideo.com/videoplayback?expire=1700021600', now: now);
      expect(at, DateTime.fromMillisecondsSinceEpoch((1700021600 - 60) * 1000));
    });

    test('без параметра — пять часов', () {
      expect(streamExpiry('https://x.googlevideo.com/videoplayback', now: now),
          now.add(const Duration(hours: 5)));
    });
  });

  group('trackFromYt', () {
    const source = YtTrack(
      videoId: 'aaaaaaaaaaa',
      title: 'Название',
      artist: '',
      duration: Duration(seconds: 200),
    );

    test('новый трек: идентификатор, удалённый источник, исполнитель по умолчанию', () {
      final track = trackFromYt(source, nowMs: 5);
      expect(track.id, 'yt:aaaaaaaaaaa');
      expect(track.ytId, 'aaaaaaaaaaa');
      expect(track.isRemote, isTrue);
      expect(track.artist, unknownArtist);
      expect(track.addedAtMs, 5);
      expect(track.localPath, isNull);
    });

    test('повторный импорт сохраняет обложку, текст и дату добавления', () {
      const existing = Track(
        id: 'yt:aaaaaaaaaaa',
        title: 'Старое',
        artist: 'А',
        artworkPath: '/a.jpg',
        lyricsPath: '/l.lrc',
        addedAtMs: 1,
      );
      final track = trackFromYt(source, existing: existing, nowMs: 5);
      expect(track.title, 'Название');
      expect(track.artworkPath, '/a.jpg');
      expect(track.lyricsPath, '/l.lrc');
      expect(track.addedAtMs, 1);
    });

    test('ytId переживает JSON, старые записи читаются без него', () {
      final track = trackFromYt(source, nowMs: 5);
      expect(Track.fromJson(track.toJson()).ytId, 'aaaaaaaaaaa');

      final old = Track.fromJson({'id': 'local:1', 'title': 'T', 'artist': 'A'});
      expect(old.ytId, isNull);
      expect(old.isRemote, isFalse);
    });
  });
}
