import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'yt_stream.dart';

/// Локальный сервер потоков: плеер просит `http://127.0.0.1:порт/yt/<videoId>`,
/// шлюз получает прямую ссылку на аудио и отдаёт её содержимое, сохраняя
/// диапазоны байт (перемотка). Нативные плееры не умеют ходить через
/// [BypassProxy], а шлюз берёт данные тем же Dio, поэтому обход работает и
/// для воспроизведения.
class YtGateway {
  YtGateway({required this.resolver, required this.dio});

  final YtStreamResolver resolver;
  final Dio dio;

  HttpServer? _server;

  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) {},
    );
  }

  /// Адрес потока для плеера. Если шлюз не запущен, адрес заведомо
  /// недоступен и плеер сообщит об ошибке, а не упадёт.
  Uri streamUri(String videoId) {
    final port = _server?.port ?? 1;
    return Uri(scheme: 'http', host: '127.0.0.1', port: port, path: '/yt/$videoId');
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final segments = request.uri.pathSegments;
    final isHead = request.method == 'HEAD';
    if (segments.length != 2 ||
        segments[0] != 'yt' ||
        !_videoId.hasMatch(segments[1]) ||
        (request.method != 'GET' && !isHead)) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }

    final videoId = segments[1];
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final cancel = CancelToken();
    unawaited(response.done.then((_) {}, onError: (Object _) {}).whenComplete(() {
      if (!cancel.isCancelled) cancel.cancel();
    }));

    var headersSent = false;
    try {
      Response<ResponseBody>? upstream;
      for (var attempt = 0; attempt < 2; attempt++) {
        final stream = await resolver.resolve(videoId, refresh: attempt > 0);
        upstream = await dio.get<ResponseBody>(
          stream.url.toString(),
          options: Options(
            responseType: ResponseType.stream,
            validateStatus: (_) => true,
            headers: {
              'user-agent': stream.userAgent,
              'range': isHead ? 'bytes=0-0' : (range ?? 'bytes=0-'),
            },
          ),
          cancelToken: cancel,
        );
        final code = upstream.statusCode ?? 0;
        if ((code == 403 || code == 410) && attempt == 0) {
          // Ссылка протухла или привязана к другому запросу: берём новую.
          await upstream.data?.stream.drain<void>();
          resolver.invalidate(videoId);
          upstream = null;
          continue;
        }
        break;
      }
      if (upstream == null) throw StateError('Нет ответа от источника');

      final body = upstream.data;
      final code = upstream.statusCode ?? 502;
      final contentRange = upstream.headers.value(HttpHeaders.contentRangeHeader);
      final upstreamLength = int.tryParse(
        upstream.headers.value(HttpHeaders.contentLengthHeader) ?? '',
      );

      // Плеер не просил диапазон: отвечаем целым файлом, а не 206.
      final wantsWhole = range == null || isHead;
      final total = _totalFromContentRange(contentRange);

      if (wantsWhole && code == 206 && total != null) {
        response.statusCode = HttpStatus.ok;
        response.headers.set(HttpHeaders.contentLengthHeader, total);
      } else {
        response.statusCode = code;
        if (contentRange != null) {
          response.headers.set(HttpHeaders.contentRangeHeader, contentRange);
        }
        if (upstreamLength != null) {
          response.headers.set(HttpHeaders.contentLengthHeader, upstreamLength);
        }
      }
      final type = upstream.headers.value(HttpHeaders.contentTypeHeader);
      if (type != null) response.headers.set(HttpHeaders.contentTypeHeader, type);
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      headersSent = true;

      if (isHead || body == null) {
        await body?.stream.drain<void>();
        await response.close();
        return;
      }
      await response.addStream(body.stream);
      await response.close();
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) {
        // Плеер закрыл соединение (перемотка или смена трека).
        try {
          await response.close();
        } catch (_) {}
        return;
      }
      debugPrint('YtGateway: $videoId: $error');
      try {
        if (!headersSent) response.statusCode = HttpStatus.badGateway;
        await response.close();
      } catch (_) {}
    }
  }

  /// Полный размер файла из заголовка `Content-Range: bytes 0-1/12345`.
  static int? _totalFromContentRange(String? header) {
    if (header == null) return null;
    final slash = header.lastIndexOf('/');
    if (slash < 0) return null;
    return int.tryParse(header.substring(slash + 1).trim());
  }
}
