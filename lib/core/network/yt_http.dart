import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'bypass/bypass_proxy.dart';

/// Dio для запросов к YouTube: при включённом обходе HTTPS идёт через
/// локальный [BypassProxy]. Тело читается как текст, JSON разбирает вызывающий.
Dio createYtDio(
  BypassProxy proxy, {
  Duration receiveTimeout = const Duration(seconds: 30),
}) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: receiveTimeout,
      sendTimeout: const Duration(seconds: 20),
      responseType: ResponseType.plain,
      validateStatus: (code) => code != null && code < 500,
    ),
  );
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient()
        ..idleTimeout = const Duration(seconds: 15)
        ..findProxy = proxy.proxyFor;
      return client;
    },
  );
  return dio;
}
