import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'yt_clients.dart';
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

  /// Размер одного запроса к googlevideo. Длинные и открытые диапазоны
  /// (`bytes=0-`) сервер отвергает с 403, поэтому файл берётся кусками.
  static const chunkSize = 512 * 1024;

  /// Причина последнего сбоя, для сообщения пользователю.
  String? lastError;

  static final _rangeHeader = RegExp(r'^bytes=(\d*)-(\d*)$');

  /// Начало и конец (включительно, `null` — до конца файла) из заголовка
  /// `Range`; `null`, если заголовка нет или он не разобран.
  @visibleForTesting
  static (int, int?)? parseRange(String? header) {
    if (header == null) return null;
    final match = _rangeHeader.firstMatch(header.trim());
    if (match == null) return null;
    final start = int.tryParse(match.group(1) ?? '');
    if (start == null) return null;
    final end = int.tryParse(match.group(2) ?? '');
    if (end != null && end < start) return null;
    return (start, end);
  }

  Future<Response<ResponseBody>> _fetchChunk(
    YtStream stream,
    int start,
    int end,
    CancelToken cancel,
  ) {
    return dio.get<ResponseBody>(
      stream.url.toString(),
      options: Options(
        responseType: ResponseType.stream,
        validateStatus: (_) => true,
        headers: {
          'user-agent': stream.userAgent,
          'range': 'bytes=$start-$end',
        },
      ),
      cancelToken: cancel,
    );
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
    final requested = parseRange(request.headers.value(HttpHeaders.rangeHeader));
    final wantsWhole = requested == null || isHead;
    final start = isHead ? 0 : (requested?.$1 ?? 0);
    final wantedEnd = isHead ? 0 : requested?.$2;

    final cancel = CancelToken();
    unawaited(response.done.then((_) {}, onError: (Object _) {}).whenComplete(() {
      if (!cancel.isCancelled) cancel.cancel();
    }));

    var headersSent = false;
    try {
      // Первый кусок: если сервер отверг ссылку, перебираем других клиентов.
      final failedClients = <int>{};
      Response<ResponseBody>? first;
      YtStream? stream;
      String? failure;
      for (var attempt = 0; attempt <= YtClient.playbackOrder.length; attempt++) {
        try {
          stream = await resolver.resolve(
            videoId,
            refresh: attempt > 0,
            avoid: failedClients,
          );
        } catch (error) {
          failure = '$error';
          break;
        }
        final limit = start + chunkSize - 1;
        final chunkEnd = wantedEnd != null && wantedEnd < limit ? wantedEnd : limit;
        final upstream = await _fetchChunk(stream, start, chunkEnd, cancel);
        final code = upstream.statusCode ?? 0;
        if (code == 200 || code == 206) {
          first = upstream;
          break;
        }
        failure = 'YouTube отклонил запрос потока (код $code)';
        await upstream.data?.stream.drain<void>();
        if (code == 416) break; // запрошено за пределами файла
        failedClients.add(stream.clientIndex);
        resolver.invalidate(videoId);
      }
      if (first == null || stream == null) {
        lastError = failure ?? 'Нет ответа от источника';
        throw StateError(lastError!);
      }
      lastError = null;

      final code = first.statusCode ?? 502;
      final total = _totalFromContentRange(
        first.headers.value(HttpHeaders.contentRangeHeader),
      );
      final type = first.headers.value(HttpHeaders.contentTypeHeader);
      if (type != null) response.headers.set(HttpHeaders.contentTypeHeader, type);
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

      // Сервер проигнорировал диапазон и прислал файл целиком: отдаём как есть.
      if (code == 200) {
        response.statusCode = HttpStatus.ok;
        final length = int.tryParse(
          first.headers.value(HttpHeaders.contentLengthHeader) ?? '',
        );
        if (length != null) response.headers.set(HttpHeaders.contentLengthHeader, length);
        headersSent = true;
        if (isHead) {
          await first.data?.stream.drain<void>();
        } else if (first.data != null) {
          await response.addStream(first.data!.stream);
        }
        await response.close();
        return;
      }

      final lastByte = total == null
          ? wantedEnd
          : (wantedEnd == null || wantedEnd >= total ? total - 1 : wantedEnd);
      if (wantsWhole && total != null) {
        response.statusCode = HttpStatus.ok;
        response.headers.set(
          HttpHeaders.contentLengthHeader,
          isHead ? total : total - start,
        );
      } else {
        response.statusCode = HttpStatus.partialContent;
        if (total != null && lastByte != null) {
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$lastByte/$total',
          );
          response.headers.set(HttpHeaders.contentLengthHeader, lastByte - start + 1);
        }
      }
      headersSent = true;

      if (isHead) {
        await first.data?.stream.drain<void>();
        await response.close();
        return;
      }

      // Остальное — последовательными кусками, пока не дойдём до конца.
      var position = start;
      Response<ResponseBody>? current = first;
      while (current != null) {
        final body = current.data;
        if (body == null) break;
        await for (final bytes in body.stream) {
          position += bytes.length;
          response.add(bytes);
        }
        final end = lastByte;
        if (end != null && position > end) break;
        if (total != null && position >= total) break;
        if (end == null && total == null) break;
        final next = end ?? total! - 1;
        final upstream = await _fetchChunk(
          stream,
          position,
          next < position + chunkSize - 1 ? next : position + chunkSize - 1,
          cancel,
        );
        final nextCode = upstream.statusCode ?? 0;
        if (nextCode != 206 && nextCode != 200) {
          // Ссылка протухла посреди потока: закрываем, плеер переспросит.
          await upstream.data?.stream.drain<void>();
          resolver.invalidate(videoId);
          lastError = 'YouTube прервал поток (код $nextCode)';
          break;
        }
        current = upstream;
      }
      await response.close();
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) {
        // Плеер закрыл соединение (перемотка или смена трека).
        try {
          await response.close();
        } catch (_) {}
        return;
      }
      lastError ??= error is DioException
          ? 'Нет связи с YouTube: ${error.message ?? error.type.name}'
          : '$error';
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
