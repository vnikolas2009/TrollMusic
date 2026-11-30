import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/services/ytmusic/yt_parser.dart';

Map<String, dynamic> _run(String text, {String? pageType}) => {
      'text': text,
      if (pageType != null)
        'navigationEndpoint': {
          'browseEndpoint': {
            'browseEndpointContextSupportedConfigs': {
              'browseEndpointContextMusicConfig': {'pageType': pageType},
            },
          },
        },
    };

Map<String, dynamic> _column(List<Map<String, dynamic>> runs) => {
      'musicResponsiveListItemFlexColumnRenderer': {
        'text': {'runs': runs},
      },
    };

Map<String, dynamic> _item(String videoId, String title, String artist, String album,
    {String duration = '3:33', bool explicit = false}) {
  return {
    'musicResponsiveListItemRenderer': {
      'playlistItemData': {'videoId': videoId},
      'thumbnail': {
        'musicThumbnailRenderer': {
          'thumbnail': {
            'thumbnails': [
              {'url': 'https://lh3.googleusercontent.com/a=w60-h60-l90-rj'},
              {'url': 'https://lh3.googleusercontent.com/a=w226-h226-l90-rj'},
            ],
          },
        },
      },
      'flexColumns': [
        _column([_run(title)]),
        _column([_run(artist, pageType: 'MUSIC_PAGE_TYPE_ARTIST')]),
        _column([_run(album, pageType: 'MUSIC_PAGE_TYPE_ALBUM')]),
      ],
      'fixedColumns': [
        {
          'musicResponsiveListItemFixedColumnRenderer': {
            'text': {
              'runs': [
                {'text': duration},
              ],
            },
          },
        },
      ],
      if (explicit)
        'badges': [
          {
            'musicInlineBadgeRenderer': {
              'icon': {'iconType': 'MUSIC_EXPLICIT_BADGE'},
            },
          },
        ],
    },
  };
}

void main() {
  group('parsePlaylistId', () {
    test('ссылки и голые идентификаторы', () {
      expect(parsePlaylistId('https://music.youtube.com/playlist?list=PLabc123_-x'), 'PLabc123_-x');
      expect(parsePlaylistId('https://www.youtube.com/watch?v=aaaaaaaaaaa&list=PLzzz'), 'PLzzz');
      expect(parsePlaylistId('https://music.youtube.com/browse/VLPLabc123'), 'PLabc123');
      expect(parsePlaylistId('VLPLabc123'), 'PLabc123');
      expect(parsePlaylistId('  PLabc123  '), 'PLabc123');
    });

    test('мусор не распознаётся', () {
      expect(parsePlaylistId(''), isNull);
      expect(parsePlaylistId('привет'), isNull);
      expect(parsePlaylistId('https://music.youtube.com/'), isNull);
      expect(parsePlaylistId('https://example.com/browse'), isNull);
    });
  });

  test('parseDuration', () {
    expect(parseDuration('3:45'), const Duration(minutes: 3, seconds: 45));
    expect(parseDuration('1:02:03'), const Duration(hours: 1, minutes: 2, seconds: 3));
    expect(parseDuration('45'), const Duration(seconds: 45));
    expect(parseDuration(null), Duration.zero);
    expect(parseDuration('a:b'), Duration.zero);
    expect(parseDuration('1:2:3:4'), Duration.zero);
  });

  test('upscaleThumb меняет размер в адресе', () {
    expect(
      upscaleThumb('https://lh3.googleusercontent.com/a=w60-h60-l90-rj'),
      'https://lh3.googleusercontent.com/a=w600-h600-l90-rj',
    );
    expect(upscaleThumb('https://i.ytimg.com/vi/x/s=s64'), 'https://i.ytimg.com/vi/x/s=s600');
    expect(upscaleThumb('https://example.com/a.jpg'), 'https://example.com/a.jpg');
  });

  group('parsePlaylistTracks', () {
    final page = {
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicPlaylistShelfRenderer': {
                    'contents': [
                      _item('aaaaaaaaaaa', 'Первая', 'Исполнитель', 'Альбом', explicit: true),
                      _item('bbbbbbbbbbb', 'Вторая', 'Другой', 'Сингл', duration: '1:02:03'),
                      {
                        'musicResponsiveListItemRenderer': {
                          // Удалённое видео: нет идентификатора.
                          'flexColumns': [
                            _column([_run('Недоступно')]),
                          ],
                        },
                      },
                      {
                        'continuationItemRenderer': {
                          'continuationEndpoint': {
                            'continuationCommand': {'token': 'NEXT_TOKEN'},
                          },
                        },
                      },
                    ],
                  },
                },
              ],
            },
          },
        },
      },
    };

    test('читает треки, длительность, обложку и пропускает записи без видео', () {
      final result = parsePlaylistTracks(page);
      expect(result.items.map((t) => t.videoId), ['aaaaaaaaaaa', 'bbbbbbbbbbb']);

      final first = result.items.first;
      expect(first.title, 'Первая');
      expect(first.artist, 'Исполнитель');
      expect(first.album, 'Альбом');
      expect(first.duration, const Duration(minutes: 3, seconds: 33));
      expect(first.explicit, isTrue);
      expect(first.thumbUrl, contains('w226-h226'));

      expect(result.items[1].explicit, isFalse);
      expect(result.items[1].duration, const Duration(hours: 1, minutes: 2, seconds: 3));
    });

    test('находит токен продолжения', () {
      expect(parsePlaylistTracks(page).continuation, 'NEXT_TOKEN');
    });

    test('страница продолжения и пустой ответ', () {
      final next = {
        'continuationContents': {
          'musicPlaylistShelfContinuation': {
            'contents': [_item('ccccccccccc', 'Третья', 'А', 'Б')],
            'continuations': [
              {
                'nextContinuationData': {'continuation': 'OLD_STYLE'},
              },
            ],
          },
        },
      };
      final result = parsePlaylistTracks(next);
      expect(result.items.single.videoId, 'ccccccccccc');
      expect(result.continuation, 'OLD_STYLE');

      final empty = parsePlaylistTracks(<String, dynamic>{});
      expect(empty.items, isEmpty);
      expect(empty.continuation, isNull);
    });
  });

  test('parsePlaylistTitle читает заголовок страницы', () {
    final json = {
      'header': {
        'musicResponsiveHeaderRenderer': {
          'title': {
            'runs': [
              {'text': 'Мой '},
              {'text': 'плейлист'},
            ],
          },
        },
      },
    };
    expect(parsePlaylistTitle(json), 'Мой плейлист');
    expect(parsePlaylistTitle(<String, dynamic>{}), isNull);
  });

  group('parseLibraryPlaylists', () {
    Map<String, dynamic> card(String? browseId, String title, {String? thumb}) => {
          'musicTwoRowItemRenderer': {
            'title': {
              'runs': [
                {'text': title},
              ],
            },
            if (browseId != null)
              'navigationEndpoint': {
                'browseEndpoint': {'browseId': browseId},
              },
            if (thumb != null)
              'thumbnailRenderer': {
                'musicThumbnailRenderer': {
                  'thumbnail': {
                    'thumbnails': [
                      {'url': 'small'},
                      {'url': thumb},
                    ],
                  },
                },
              },
          },
        };

    test('берёт плейлисты, пропускает служебные карточки и дубликаты', () {
      final json = {
        'contents': {
          'gridRenderer': {
            'items': [
              card('FEmusic_playlist_creator', 'Новый плейлист'),
              card(null, 'Без ссылки'),
              card('VLLM', 'Понравившиеся'),
              card('VLSE', 'Загруженное'),
              card('VLPL111', 'Дорога', thumb: 'big'),
              card('VLPL111', 'Дорога ещё раз'),
              card('VLPL222', 'Работа'),
            ],
            'continuations': [
              {
                'nextContinuationData': {'continuation': 'tok1'},
              },
            ],
          },
        },
      };
      final page = parseLibraryPlaylists(json);
      expect(page.items.map((p) => p.id), ['PL111', 'PL222']);
      expect(page.items.first.title, 'Дорога');
      expect(page.items.first.thumbUrl, 'big');
      expect(page.items.last.thumbUrl, isNull);
      expect(page.continuation, 'tok1');
    });

    test('пустой ответ даёт пустой список без продолжения', () {
      final page = parseLibraryPlaylists(<String, dynamic>{});
      expect(page.items, isEmpty);
      expect(page.continuation, isNull);
    });
  });
}
