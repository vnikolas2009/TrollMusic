import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'yt_models.dart';

/// Вход в аккаунт YouTube Music по cookie веб-сессии (так же, как в Metrolist).
/// Cookie равны доступу к аккаунту: они лежат только в защищённом хранилище
/// (Keychain / Keystore), не попадают в резервную копию медиатеки и в журнал.

const ytMusicOrigin = 'https://music.youtube.com';

/// Cookie сессии, без которых запросы от имени аккаунта не пройдут.
const _sessionCookies = ['SID', '__Secure-3PSID', '__Secure-1PSID'];
const _apisidCookies = ['SAPISID', '__Secure-3PAPISID', '__Secure-1PAPISID'];

/// Строка заголовка `Cookie` в словарь. Лишние пробелы и записи без `=`
/// пропускаются; значение может содержать `=`.
Map<String, String> parseCookieHeader(String header) {
  final map = <String, String>{};
  for (final part in header.split(';')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    final name = part.substring(0, i).trim();
    if (name.isEmpty) continue;
    map[name] = part.substring(i + 1).trim();
  }
  return map;
}

/// Заголовок `Cookie` из пар «имя — значение». Записи с пустым именем или
/// значением пропускаются.
String buildCookieHeader(Iterable<MapEntry<String, String>> cookies) {
  return [
    for (final c in cookies)
      if (c.key.isNotEmpty && c.value.isNotEmpty) '${c.key}=${c.value}',
  ].join('; ');
}

/// Значение для подписи запросов: `SAPISID`, а если его нет —
/// `__Secure-3PAPISID` или `__Secure-1PAPISID` (порядок как в InnerTubeX).
String? sapisidOf(String cookieHeader) {
  final map = parseCookieHeader(cookieHeader);
  for (final name in _apisidCookies) {
    final value = map[name];
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

/// Есть ли в cookie всё нужное для входа: ключ подписи и cookie сессии.
bool isSignedInCookie(String cookieHeader) {
  if (sapisidOf(cookieHeader) == null) return false;
  final map = parseCookieHeader(cookieHeader);
  return _sessionCookies.any((name) => (map[name] ?? '').isNotEmpty);
}

/// Значение заголовка `Authorization`: `SAPISIDHASH <секунды>_<SHA-1>`, где
/// SHA-1 считается от строки «секунды SAPISID источник».
String sapisidHash(String sapisid, {String origin = ytMusicOrigin, int? nowSeconds}) {
  final seconds = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final digest = sha1.convert(utf8.encode('$seconds $sapisid $origin'));
  return 'SAPISIDHASH ${seconds}_$digest';
}

/// Где лежит cookie сессии.
abstract class YtCookieStore {
  Future<String?> read();
  Future<void> write(String cookie);
  Future<void> clear();
}

/// Хранилище в Keychain (iOS) и Keystore (Android).
class SecureYtCookieStore implements YtCookieStore {
  SecureYtCookieStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'ytmusic_cookie';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String cookie) => _storage.write(key: _key, value: cookie);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// Текущий сеанс: cookie в памяти и в хранилище, заголовки для запросов.
class YtAuth {
  YtAuth(this._store);

  final YtCookieStore _store;
  String? _cookie;

  bool get signedIn => _cookie != null;

  /// Читает сохранённый сеанс. Если хранилище недоступно или данные не
  /// расшифровались (например, после переноса на другое устройство), сеанс
  /// сбрасывается: войти заново проще, чем остаться с неработающим входом.
  Future<void> load() async {
    try {
      final saved = await _store.read();
      if (saved != null && isSignedInCookie(saved)) {
        _cookie = saved;
        return;
      }
      if (saved != null) await _store.clear();
    } catch (error) {
      debugPrint('YtAuth: не удалось прочитать сеанс: ${error.runtimeType}');
      try {
        await _store.clear();
      } catch (_) {}
    }
    _cookie = null;
  }

  /// Сохраняет сеанс после входа. Если сохранить не удалось, вход не
  /// засчитывается: иначе сеанс пропал бы при следующем запуске.
  Future<void> signIn(String cookie) async {
    if (!isSignedInCookie(cookie)) {
      throw YtException('Вход не завершён: YouTube не выдал данные сеанса');
    }
    try {
      await _store.write(cookie);
    } catch (error) {
      throw YtException(
        'Не удалось сохранить сеанс в защищённом хранилище устройства: '
        '${error.runtimeType}',
      );
    }
    _cookie = cookie;
  }

  Future<void> signOut() async {
    _cookie = null;
    try {
      await _store.clear();
    } catch (_) {}
  }

  /// Заголовки запроса от имени аккаунта; пусто, если входа нет.
  Map<String, String> headers({int? nowSeconds}) {
    final cookie = _cookie;
    if (cookie == null) return const {};
    final sapisid = sapisidOf(cookie);
    return {
      'cookie': cookie,
      'x-goog-authuser': '0',
      if (sapisid != null)
        'authorization': sapisidHash(sapisid, nowSeconds: nowSeconds),
    };
  }
}
