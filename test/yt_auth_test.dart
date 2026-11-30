import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/services/ytmusic/yt_auth.dart';
import 'package:trollmusic/services/ytmusic/yt_clients.dart';
import 'package:trollmusic/services/ytmusic/yt_innertube.dart';
import 'package:trollmusic/services/ytmusic/yt_models.dart';

const _cookie = 'SID=s1; __Secure-3PSID=s3; SAPISID=abc123; PREF=f6=40000000';

class _MemoryStore implements YtCookieStore {
  _MemoryStore([this.value]);

  String? value;
  bool failWrite = false;
  bool failRead = false;
  int clears = 0;

  @override
  Future<String?> read() async {
    if (failRead) throw StateError('нет ключа');
    return value;
  }

  @override
  Future<void> write(String cookie) async {
    if (failWrite) throw StateError('нет доступа');
    value = cookie;
  }

  @override
  Future<void> clear() async {
    clears++;
    value = null;
  }
}

/// Запоминает заголовки последнего запроса и отвечает заданным кодом.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter({this.status = 200, this.body = '{}'});

  final int status;
  final String body;
  Map<String, dynamic>? lastHeaders;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    lastHeaders = Map.of(options.headers);
    return ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('cookie', () {
    test('parseCookieHeader: значения с «=», пробелы, мусор', () {
      final map = parseCookieHeader(' A=1;B=x=y ;; =oops; C ; D= ');
      expect(map, {'A': '1', 'B': 'x=y', 'D': ''});
    });

    test('buildCookieHeader пропускает пустые имена и значения', () {
      final header = buildCookieHeader([
        const MapEntry('SID', 'a'),
        const MapEntry('', 'b'),
        const MapEntry('X', ''),
        const MapEntry('SAPISID', 'c'),
      ]);
      expect(header, 'SID=a; SAPISID=c');
    });

    test('sapisidOf: порядок SAPISID, 3PAPISID, 1PAPISID', () {
      expect(sapisidOf('SAPISID=a; __Secure-3PAPISID=b'), 'a');
      expect(sapisidOf('__Secure-3PAPISID=b; __Secure-1PAPISID=c'), 'b');
      expect(sapisidOf('__Secure-1PAPISID=c'), 'c');
      expect(sapisidOf('SID=1'), isNull);
    });

    test('isSignedInCookie требует ключ подписи и cookie сессии', () {
      expect(isSignedInCookie(_cookie), isTrue);
      expect(isSignedInCookie('SAPISID=abc123'), isFalse);
      expect(isSignedInCookie('SID=s1; __Secure-3PSID=s3'), isFalse);
      expect(isSignedInCookie(''), isFalse);
    });
  });

  group('sapisidHash', () {
    // Эталон посчитан отдельно: SHA-1 от «время SAPISID источник».
    test('совпадает с эталонным SHA-1', () {
      expect(
        sapisidHash('abc123', nowSeconds: 1700000000),
        'SAPISIDHASH 1700000000_597a8411c1c01f9c14cea84b6ec377b76d93be6e',
      );
      expect(
        sapisidHash('xyz', origin: 'https://www.youtube.com', nowSeconds: 1700000000),
        'SAPISIDHASH 1700000000_4104cc6f95720ce2f621ba4619cd60068570557c',
      );
    });
  });

  group('YtAuth', () {
    test('загружает сохранённый сеанс', () async {
      final auth = YtAuth(_MemoryStore(_cookie));
      expect(auth.signedIn, isFalse);
      await auth.load();
      expect(auth.signedIn, isTrue);
    });

    test('битый сеанс в хранилище сбрасывается', () async {
      final store = _MemoryStore('SID=только-часть');
      final auth = YtAuth(store);
      await auth.load();
      expect(auth.signedIn, isFalse);
      expect(store.value, isNull);
    });

    test('сбой чтения хранилища не роняет запуск', () async {
      final store = _MemoryStore(_cookie)..failRead = true;
      final auth = YtAuth(store);
      await auth.load();
      expect(auth.signedIn, isFalse);
      expect(store.clears, 1);
    });

    test('signIn сохраняет сеанс, отказывает при неполных cookie', () async {
      final store = _MemoryStore();
      final auth = YtAuth(store);
      await expectLater(auth.signIn('SID=1'), throwsA(isA<YtException>()));
      expect(auth.signedIn, isFalse);

      await auth.signIn(_cookie);
      expect(auth.signedIn, isTrue);
      expect(store.value, _cookie);
    });

    test('если сохранить нельзя, вход не засчитывается', () async {
      final auth = YtAuth(_MemoryStore()..failWrite = true);
      await expectLater(auth.signIn(_cookie), throwsA(isA<YtException>()));
      expect(auth.signedIn, isFalse);
    });

    test('signOut стирает сеанс и заголовки', () async {
      final store = _MemoryStore(_cookie);
      final auth = YtAuth(store);
      await auth.load();
      await auth.signOut();
      expect(auth.signedIn, isFalse);
      expect(store.value, isNull);
      expect(auth.headers(), isEmpty);
    });

    test('headers: Cookie, номер аккаунта и подпись', () async {
      final auth = YtAuth(_MemoryStore(_cookie));
      await auth.load();
      final headers = auth.headers(nowSeconds: 1700000000);
      expect(headers['cookie'], _cookie);
      expect(headers['x-goog-authuser'], '0');
      expect(headers['authorization'],
          'SAPISIDHASH 1700000000_597a8411c1c01f9c14cea84b6ec377b76d93be6e');
    });
  });

  group('YtInnerTube и сеанс', () {
    Future<(YtInnerTube, _FakeAdapter)> tube({
      required bool signedIn,
      int status = 200,
    }) async {
      final adapter = _FakeAdapter(status: status);
      final dio = Dio(BaseOptions(validateStatus: (code) => code != null && code < 500))
        ..httpClientAdapter = adapter;
      final auth = YtAuth(_MemoryStore(signedIn ? _cookie : null));
      await auth.load();
      return (YtInnerTube(dio: dio, auth: auth), adapter);
    }

    test('browse подписывается от имени аккаунта', () async {
      final (client, adapter) = await tube(signedIn: true);
      await client.browse(browseId: 'VLLM');
      final headers = adapter.lastHeaders!;
      expect(headers['cookie'], _cookie);
      expect((headers['authorization'] as String), startsWith('SAPISIDHASH '));
      expect(headers['x-goog-authuser'], '0');
    });

    test('без входа заголовков аккаунта нет', () async {
      final (client, adapter) = await tube(signedIn: false);
      await client.browse(browseId: 'VLPLabc');
      final headers = adapter.lastHeaders!;
      expect(headers.containsKey('cookie'), isFalse);
      expect(headers.containsKey('authorization'), isFalse);
    });

    test('403 при входе означает истёкший сеанс', () async {
      final (client, _) = await tube(signedIn: true, status: 403);
      await expectLater(client.browse(browseId: 'VLLM'), throwsA(isA<YtAuthExpired>()));
    });

    test('403 без входа — обычная ошибка', () async {
      final (client, _) = await tube(signedIn: false, status: 403);
      await expectLater(
        client.browse(browseId: 'VLLM'),
        throwsA(isA<YtException>().having((e) => e is YtAuthExpired, 'истёк', isFalse)),
      );
    });

    test('player уходит без cookie даже при входе', () async {
      final (client, adapter) = await tube(signedIn: true);
      await client.player('aaaaaaaaaaa', YtClient.androidVr1_65_10);
      expect(adapter.lastHeaders!.containsKey('cookie'), isFalse);
      expect(adapter.lastHeaders!.containsKey('authorization'), isFalse);
    });

    test('libraryPlaylists без входа бросает ошибку и не ходит в сеть', () async {
      final (client, adapter) = await tube(signedIn: false);
      await expectLater(client.libraryPlaylists(), throwsA(isA<YtException>()));
      expect(adapter.calls, 0);
    });
  });
}
