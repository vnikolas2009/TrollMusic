import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';

import '../../core/network/bypass/bypass_proxy.dart';
import '../../core/network/yt_http.dart';
import '../../core/storage/settings.dart';
import 'yt_auth.dart';
import 'yt_gateway.dart';
import 'yt_innertube.dart';
import 'yt_stream.dart';

/// Всё, что нужно для работы с YouTube Music: прокси обхода, клиент InnerTube,
/// получение ссылок на аудио и локальный шлюз для плеера.
class YtServices {
  YtServices._({
    required this.proxy,
    required this.dio,
    required this.auth,
    required this.tube,
    required this.resolver,
    required this.gateway,
    required Settings settings,
  }) : _settings = settings;

  final BypassProxy proxy;
  final Dio dio;
  final YtAuth auth;
  final YtInnerTube tube;
  final YtStreamResolver resolver;
  final YtGateway gateway;
  final Settings _settings;

  /// Создаёт сервисы и запускает локальные серверы. Язык и регион контента
  /// берутся из системных настроек устройства.
  static Future<YtServices> start(Settings settings) async {
    final proxy = BypassProxy()
      ..enabled = settings.ytBypass
      ..split = settings.ytBypassSplit;
    await proxy.start();

    final dio = createYtDio(proxy, receiveTimeout: const Duration(minutes: 2));
    final auth = YtAuth(SecureYtCookieStore());
    await auth.load();

    final locale = PlatformDispatcher.instance.locale;
    final tube = YtInnerTube(
      dio: dio,
      hl: locale.languageCode,
      gl: locale.countryCode,
      auth: auth,
    );
    final resolver = YtStreamResolver(tube: tube);
    final gateway = YtGateway(resolver: resolver, dio: dio);
    await gateway.start();

    return YtServices._(
      proxy: proxy,
      dio: dio,
      auth: auth,
      tube: tube,
      resolver: resolver,
      gateway: gateway,
      settings: settings,
    );
  }

  bool get signedIn => auth.signedIn;

  /// Выход из аккаунта. Cookie самого WebView тоже стираются, иначе следующий
  /// вход молча подхватил бы тот же аккаунт Google; побочно это разлогинивает
  /// сайты во встроенном браузере.
  Future<void> signOut() async {
    await auth.signOut();
    try {
      await WebviewCookieManager().clearCookies();
    } catch (_) {}
  }

  bool get bypassEnabled => _settings.ytBypass;
  bool get splitEnabled => _settings.ytBypassSplit;

  /// Включает или выключает обход; действует на новые соединения сразу.
  void setBypass(bool value) {
    _settings.ytBypass = value;
    proxy.enabled = value;
  }

  void setSplit(bool value) {
    _settings.ytBypassSplit = value;
    proxy.split = value;
  }
}
