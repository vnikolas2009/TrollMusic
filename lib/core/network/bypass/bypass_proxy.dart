import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'doh_resolver.dart';
import 'tls_split.dart';

/// Локальный прокси для HTTPS-запросов приложения (только `CONNECT`).
///
/// Обходит блокировки без VPN двумя приёмами: имя сервера определяется через
/// DNS поверх HTTPS, а первое сообщение TLS уходит двумя записями в разных
/// TCP-сегментах (см. `tls_split.dart`). Шифрование и сертификаты остаются
/// теми же: прокси передаёт байты как есть и ничего не расшифровывает.
class BypassProxy {
  BypassProxy({DohResolver? resolver}) : _resolver = resolver ?? DohResolver();

  final DohResolver _resolver;
  ServerSocket? _server;

  /// Пока `false`, запросы идут напрямую, прокси их не видит.
  bool enabled = true;

  /// Дробить ли первое сообщение TLS. Без этого остаётся только DoH.
  bool split = true;

  bool get running => _server != null;
  int? get port => _server?.port;

  Future<void> start() async {
    if (_server != null) return;
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(
      (client) => _Tunnel(client, _resolver, () => split).run(),
      onError: (Object _) {},
    );
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
  }

  /// Для `HttpClient.findProxy`: через прокси идут только HTTPS-запросы.
  String proxyFor(Uri uri) {
    final p = port;
    if (!enabled || p == null || uri.scheme != 'https') return 'DIRECT';
    return 'PROXY 127.0.0.1:$p';
  }
}

enum _Phase { head, connecting, hello, sending, relay }

/// Одно соединение клиента: `CONNECT host:port`, затем передача байтов.
class _Tunnel {
  _Tunnel(this._client, this._resolver, this._split);

  final Socket _client;
  final DohResolver _resolver;
  final bool Function() _split;

  final _head = BytesBuilder();
  final _hello = BytesBuilder();
  final _pending = BytesBuilder();

  StreamSubscription<Uint8List>? _clientSub;
  Socket? _upstream;
  _Phase _phase = _Phase.head;
  bool _closed = false;

  void run() {
    _client.setOption(SocketOption.tcpNoDelay, true);
    _clientSub = _client.listen(
      _onClientData,
      onDone: _close,
      onError: (Object _) => _close(),
      cancelOnError: true,
    );
  }

  void _onClientData(Uint8List data) {
    switch (_phase) {
      case _Phase.head:
        _head.add(data);
        final bytes = _head.toBytes();
        final end = _indexOfHeadEnd(bytes);
        if (end < 0) {
          if (bytes.length > 16 * 1024) _close();
          return;
        }
        _phase = _Phase.connecting;
        _clientSub?.pause();
        final leftover = Uint8List.sublistView(bytes, end + 4);
        unawaited(_open(latin1.decode(bytes, allowInvalid: true), leftover));
      case _Phase.connecting:
      case _Phase.sending:
        _pending.add(data);
      case _Phase.hello:
        _onHelloData(data);
      case _Phase.relay:
        _upstream?.add(data);
    }
  }

  int _indexOfHeadEnd(Uint8List bytes) {
    for (var i = 0; i + 3 < bytes.length; i++) {
      if (bytes[i] == 13 && bytes[i + 1] == 10 && bytes[i + 2] == 13 && bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  Future<void> _open(String head, Uint8List leftover) async {
    final line = head.split('\r\n').first.split(' ');
    if (line.length < 2 || line.first.toUpperCase() != 'CONNECT') {
      _client.add(utf8.encode('HTTP/1.1 405 Method Not Allowed\r\n\r\n'));
      _close();
      return;
    }
    final target = line[1];
    final colon = target.lastIndexOf(':');
    final host = colon < 0 ? target : target.substring(0, colon);
    final port = colon < 0 ? 443 : (int.tryParse(target.substring(colon + 1)) ?? 443);

    Socket? upstream;
    try {
      final addresses = await _resolver.resolve(host);
      for (final address in addresses) {
        try {
          upstream = await Socket.connect(
            address,
            port,
            timeout: const Duration(seconds: 6),
          );
          break;
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      upstream = null;
    }

    if (upstream == null || _closed) {
      if (!_closed) _client.add(utf8.encode('HTTP/1.1 502 Bad Gateway\r\n\r\n'));
      upstream?.destroy();
      _close();
      return;
    }

    upstream.setOption(SocketOption.tcpNoDelay, true);
    _upstream = upstream;
    upstream.listen(
      (data) {
        if (!_closed) _client.add(data);
      },
      onDone: _close,
      onError: (Object _) => _close(),
      cancelOnError: true,
    );

    _client.add(utf8.encode('HTTP/1.1 200 Connection Established\r\n\r\n'));
    _phase = _Phase.hello;
    if (leftover.isNotEmpty) _onHelloData(leftover);
    _clientSub?.resume();
  }

  /// Копит байты первой записи TLS и отправляет её на сервер.
  void _onHelloData(Uint8List data) {
    _hello.add(data);
    final bytes = _hello.toBytes();

    if (!looksLikeTlsHandshake(bytes) && bytes.length >= 3) {
      _phase = _Phase.relay;
      _upstream?.add(bytes);
      return;
    }
    final need = tlsRecordLength(bytes);
    if (need == null || bytes.length < need) return;

    _phase = _Phase.sending;
    _clientSub?.pause();
    final record = Uint8List.sublistView(bytes, 0, need);
    final rest = Uint8List.sublistView(bytes, need);
    unawaited(_sendHello(Uint8List.fromList(record), Uint8List.fromList(rest)));
  }

  Future<void> _sendHello(Uint8List record, Uint8List rest) async {
    final upstream = _upstream;
    if (upstream == null) return;
    try {
      final parts = _split() ? splitClientHello(record) : [record];
      for (var i = 0; i < parts.length; i++) {
        upstream.add(parts[i]);
        await upstream.flush();
        if (i < parts.length - 1) {
          await Future<void>.delayed(const Duration(milliseconds: 8));
        }
      }
      if (rest.isNotEmpty) upstream.add(rest);
      final queued = _pending.takeBytes();
      if (queued.isNotEmpty) upstream.add(queued);
      _phase = _Phase.relay;
      _clientSub?.resume();
    } catch (_) {
      _close();
    }
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _clientSub?.cancel();
    _client.destroy();
    _upstream?.destroy();
  }
}
