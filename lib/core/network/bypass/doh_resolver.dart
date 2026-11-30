import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// IPv4-адреса из JSON-ответа DNS поверх HTTPS (формат Google и Cloudflare).
List<String> parseDohAnswer(String body) {
  try {
    final json = jsonDecode(body);
    if (json is! Map) return const [];
    final answers = json['Answer'];
    if (answers is! List) return const [];
    return [
      for (final answer in answers)
        if (answer is Map &&
            answer['type'] == 1 &&
            answer['data'] is String &&
            _isIpv4(answer['data'] as String))
          answer['data'] as String,
    ];
  } catch (_) {
    return const [];
  }
}

bool _isIpv4(String value) {
  final parts = value.split('.');
  if (parts.length != 4) return false;
  for (final part in parts) {
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255) return false;
  }
  return true;
}

/// Разрешение имён через DNS поверх HTTPS: ответ провайдерского DNS
/// подменяют или блокируют, а запрос к DoH-серверу по IP от него защищён.
class DohResolver {
  DohResolver();

  /// Серверы опрашиваются по очереди; адрес вместо имени исключает
  /// обращение к обычному DNS.
  static const endpoints = <String>[
    'https://1.1.1.1/dns-query',
    'https://8.8.8.8/resolve',
    'https://9.9.9.9:5053/dns-query',
  ];

  static const _cacheTtl = Duration(minutes: 5);

  final _cache = <String, ({DateTime at, List<InternetAddress> addresses})>{};

  Future<List<InternetAddress>> resolve(String host) async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return [literal];

    final cached = _cache[host];
    if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
      return cached.addresses;
    }

    for (final endpoint in endpoints) {
      final ips = await _query(endpoint, host);
      if (ips.isEmpty) continue;
      final addresses = [
        for (final ip in ips)
          if (InternetAddress.tryParse(ip) != null) InternetAddress(ip),
      ];
      if (addresses.isEmpty) continue;
      _cache[host] = (at: DateTime.now(), addresses: addresses);
      return addresses;
    }

    // Все DoH-серверы недоступны: обычный DNS лучше, чем ничего.
    return InternetAddress.lookup(host, type: InternetAddressType.IPv4);
  }

  Future<List<String>> _query(String endpoint, String host) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..findProxy = ((_) => 'DIRECT');
    try {
      final uri = Uri.parse(endpoint).replace(
        queryParameters: {'name': host, 'type': 'A'},
      );
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 5));
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        await response.drain<void>();
        return const [];
      }
      final body = await response.transform(utf8.decoder).join().timeout(
            const Duration(seconds: 5),
          );
      return parseDohAnswer(body);
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }
}
