import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../services/ytmusic/yt_auth.dart';

/// Вход в аккаунт YouTube Music: страница входа Google в WebView. Пароль вводится
/// на странице Google, приложение его не видит. После перехода на
/// music.youtube.com из WebView берутся cookie сессии и сохраняются в защищённом
/// хранилище. Закрывается с `true`, если вход выполнен.
class YtLoginScreen extends ConsumerStatefulWidget {
  const YtLoginScreen({super.key});

  @override
  ConsumerState<YtLoginScreen> createState() => _YtLoginScreenState();
}

class _YtLoginScreenState extends ConsumerState<YtLoginScreen> {
  static const _loginUrl =
      'https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fmusic.youtube.com';

  // На iOS у WKWebView в user-agent нет слова Safari, и Google может отказать
  // во входе как «небезопасному браузеру». На Android остаётся стандартный
  // user-agent WebView, как в Metrolist.
  static const _iosUserAgent = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

  late final WebViewController _controller;
  int _progress = 0;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onNavigationRequest: (request) {
            final scheme = Uri.tryParse(request.url)?.scheme;
            final allowed = scheme == 'https' || request.url == 'about:blank';
            return allowed ? NavigationDecision.navigate : NavigationDecision.prevent;
          },
          onPageFinished: _onPageFinished,
        ),
      );
    if (Platform.isIOS) controller.setUserAgent(_iosUserAgent);
    controller.loadRequest(Uri.parse(_loginUrl));
    _controller = controller;
  }

  /// Как только открылся music.youtube.com, проверяет, появились ли cookie
  /// входа. Пока их нет (например, открылась страница согласия), ждёт.
  Future<void> _onPageFinished(String url) async {
    if (_saving || Uri.tryParse(url)?.host != 'music.youtube.com') return;
    _saving = true;
    try {
      final cookies = await WebviewCookieManager().getCookies(ytMusicOrigin);
      final header = buildCookieHeader(
        cookies.map((cookie) => MapEntry(cookie.name, cookie.value)),
      );
      if (!isSignedInCookie(header)) return;

      await ref.read(ytProvider).auth.signIn(header);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Вход в YouTube Music')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Вход выполняется на странице Google: приложение не видит пароль. '
              'Сохраняется только сеанс, в защищённом хранилище устройства.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.4),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
            ),
          if (_progress < 100) LinearProgressIndicator(value: _progress / 100, minHeight: 2),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
