import 'dart:async';

import 'package:http/http.dart' as http;

import '../../core/error_sanitizer.dart';
import '../../core/site_profile.dart';
import '../pornhub_exception.dart';

typedef NetworkLogWriter = void Function(String message);

final _cookieSplitLookahead = RegExp(r",\s*(?=[!#$%&'*+\-.^_`|~0-9A-Za-z]+=)");
final _validCookieName = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");
final _expiredMaxAge = RegExp(r'max-age=\s*(0|-\d+)\b');

final class SiteHttpSession {
  SiteHttpSession(
    this._http,
    this._record, {
    required Map<String, String> refreshHeaders,
    this.retryBackoff = const Duration(milliseconds: 350),
  }) : _refreshHeaders = Map.unmodifiable(refreshHeaders) {
    // Avoid age-verification interstitials on regional mirrors.
    _cookies['accessAgeDisclaimerPH'] = '1';
  }

  static const _maxRedirects = 5;

  final http.Client _http;
  final NetworkLogWriter _record;
  final Map<String, String> _refreshHeaders;
  final Duration retryBackoff;
  final _cookies = <String, String>{};
  var _requestSequence = 0;

  String get cookieHeader => _cookieHeaderFor(desktopRequest: false);

  String _cookieHeaderFor({required bool desktopRequest}) {
    final entries = <String>[];
    for (final entry in _cookies.entries) {
      final lowerKey = entry.key.toLowerCase();
      if (lowerKey == 'platform' && entry.value.toLowerCase() == 'pc') {
        continue;
      }
      if (desktopRequest && (lowerKey == 'platform' || lowerKey == 'ua')) {
        continue;
      }
      entries.add('${entry.key}=${entry.value}');
    }
    return entries.join('; ');
  }

  Future<http.Response> get(
    Uri uri, {
    required Map<String, String> headers,
    bool retry = true,
    Duration timeout = const Duration(seconds: 25),
    bool captureSessionCookies = true,
  }) async {
    final target = SiteProfile.canonicalize(uri);
    final requestId = ++_requestSequence;
    final attempts = retry ? 2 : 1;

    for (var attempt = 1; attempt <= attempts; attempt++) {
      final stopwatch = Stopwatch()..start();
      _record(
        'HTTP #$requestId start attempt=$attempt '
        'target=${_diagnosticTarget(target)} cookies=${_cookies.length}',
      );
      try {
        final response = await _sendWithRedirects(
          target,
          requestId: requestId,
          headers: headers,
          retry: attempt > 1,
          timeout: timeout,
          captureSessionCookies: captureSessionCookies,
        );
        stopwatch.stop();
        _record(
          'HTTP #$requestId response attempt=$attempt '
          'status=${response.statusCode} ms=${stopwatch.elapsedMilliseconds} '
          'server=${response.headers['server'] ?? '-'} '
          'retry_after=${response.headers['retry-after'] ?? '-'} '
          'cookies=${_cookies.length}',
        );

        final status = response.statusCode;
        if (status >= 200 && status < 300) return response;
        if (attempt < attempts && _isRetryable(status)) {
          if (status == 429) {
            // An immediate retry only deepens rate limiting. Wait for a short
            // Retry-After; anything longer is reported to the user instead.
            final delay = _retryAfter(response);
            if (delay == null) {
              throw PornhubClientException(
                _statusMessage(status),
                statusCode: status,
              );
            }
            await Future<void>.delayed(delay);
          } else if (status == 403) {
            await _refreshSession(requestId);
          } else if (retryBackoff > Duration.zero) {
            await Future<void>.delayed(retryBackoff);
          }
          continue;
        }
        throw PornhubClientException(
          _statusMessage(status),
          statusCode: status,
        );
      } on PornhubClientException {
        rethrow;
      } catch (error) {
        stopwatch.stop();
        _record(
          'HTTP #$requestId failure attempt=$attempt '
          'ms=${stopwatch.elapsedMilliseconds} error=${sanitizeError(error)}',
        );
        if (attempt < attempts) {
          if (retryBackoff > Duration.zero) {
            await Future<void>.delayed(retryBackoff);
          }
          continue;
        }
      }
    }

    throw const PornhubClientException(
      'Не удалось связаться с сайтом. Проверьте интернет и повторите.',
      offline: true,
    );
  }

  /// Follows 3xx redirects explicitly so `dart:io` never replaces our mobile
  /// `User-Agent` with `Dart/<ver>` on redirect hops and intermediate
  /// `Set-Cookie` headers are captured cleanly.
  Future<http.Response> _sendWithRedirects(
    Uri initialTarget, {
    required int requestId,
    required Map<String, String> headers,
    required bool retry,
    required Duration timeout,
    required bool captureSessionCookies,
  }) async {
    var current = initialTarget;
    final deadline = DateTime.now().add(timeout);

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('Request timed out', timeout);
      }
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers.addAll(
          _requestHeaders(
            current,
            headers,
            retry: retry,
            captureSessionCookies: captureSessionCookies,
          ),
        );
      final streamed = await _http.send(request).timeout(remaining);
      final afterHeaders = deadline.difference(DateTime.now());
      if (afterHeaders <= Duration.zero) {
        throw TimeoutException('Request timed out', timeout);
      }
      final response = await http.Response.fromStream(
        streamed,
      ).timeout(afterHeaders);
      if (captureSessionCookies && SiteProfile.isSiteHost(current.host)) {
        _captureCookies(response);
      }
      if (!_isRedirect(response.statusCode) || hop == _maxRedirects) {
        return response;
      }
      final location = response.headers['location']?.trim();
      if (location == null || location.isEmpty) return response;
      final resolved = current.resolve(location);
      if (resolved.scheme != 'http' && resolved.scheme != 'https') {
        return response;
      }
      current = SiteProfile.canonicalize(resolved);
      _record(
        'HTTP #$requestId redirect hop=${hop + 1} '
        'status=${response.statusCode} to=${_diagnosticTarget(current)}',
      );
    }

    throw StateError('Unreachable redirect loop termination.');
  }

  bool _isRedirect(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  /// Parses a `Retry-After` header given in seconds, capped to a short wait.
  Duration? _retryAfter(http.Response response) {
    final seconds = int.tryParse(response.headers['retry-after']?.trim() ?? '');
    if (seconds == null || seconds < 0 || seconds > 3) return null;
    return Duration(seconds: seconds);
  }

  Map<String, String> _requestHeaders(
    Uri target,
    Map<String, String> headers, {
    required bool retry,
    required bool captureSessionCookies,
  }) {
    final sendCookies = SiteProfile.isSiteHost(target.host);
    final cookies = sendCookies
        ? _cookieHeaderFor(desktopRequest: !captureSessionCookies)
        : '';
    return {
      'User-Agent': SiteProfile.userAgent,
      'Accept-Language': SiteProfile.acceptLanguage,
      'DNT': '1',
      if (cookies.isNotEmpty) 'Cookie': cookies,
      ...headers,
      if (retry) ...{'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
    };
  }

  void _captureCookies(http.Response response) {
    final raw = response.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;

    // Split folded Set-Cookie headers at `,<spaces><cookie-name>=` boundaries
    // first so commas inside cookie values or `Expires=Thu, 01 Jan...` stay
    // intact instead of truncating values.
    for (final entry in raw.split(_cookieSplitLookahead)) {
      final parts = entry.split(';');
      final pair = parts.first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      if (!_validCookieName.hasMatch(name)) continue;
      final value = pair.substring(eq + 1).trim();
      if (name.toLowerCase() == 'platform' && value.toLowerCase() == 'pc') {
        // Never allow desktop layout cookies to poison the mobile session jar.
        continue;
      }
      final attributes = parts.skip(1).join(';').toLowerCase();
      final expired =
          value.isEmpty ||
          value == 'deleted' ||
          _expiredMaxAge.hasMatch(attributes) ||
          attributes.contains('1970');
      // Re-insert so the eviction below drops the least recently set cookie.
      _cookies.remove(name);
      if (!expired) _cookies[name] = value;
    }
    while (_cookies.length > 32) {
      final oldest = _cookies.keys.firstWhere(
        (key) => key != 'accessAgeDisclaimerPH',
        orElse: () => _cookies.keys.first,
      );
      _cookies.remove(oldest);
    }
  }

  Future<void>? _refreshing;

  /// Concurrent 403s share one homepage fetch instead of each starting their own.
  Future<void> _refreshSession(int requestId) => _refreshing ??=
      _doRefreshSession(requestId).whenComplete(() => _refreshing = null);

  Future<void> _doRefreshSession(int requestId) async {
    final uri = Uri.https(SiteProfile.host, '/');
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _sendWithRedirects(
        uri,
        requestId: requestId,
        headers: _refreshHeaders,
        retry: true,
        timeout: const Duration(seconds: 15),
        captureSessionCookies: true,
      );
      stopwatch.stop();
      _record(
        'HTTP #$requestId session_refresh status=${response.statusCode} '
        'ms=${stopwatch.elapsedMilliseconds} cookies=${_cookies.length}',
      );
    } catch (error) {
      stopwatch.stop();
      _record(
        'HTTP #$requestId session_refresh_failure '
        'ms=${stopwatch.elapsedMilliseconds} error=${sanitizeError(error)}',
      );
    }
  }

  bool _isRetryable(int statusCode) =>
      statusCode == 403 ||
      statusCode == 429 ||
      statusCode == 502 ||
      statusCode == 503 ||
      statusCode == 504;

  String _statusMessage(int statusCode) {
    return switch (statusCode) {
      403 => 'Сайт временно отклонил запрос (403). Повторите попытку.',
      429 => 'Слишком много запросов. Повторите немного позже.',
      451 => 'Контент недоступен в вашем регионе.',
      _ => 'Сайт ответил с ошибкой $statusCode.',
    };
  }

  void close() {
    _record(
      'SESSION close requests=$_requestSequence cookies=${_cookies.length}',
    );
    _http.close();
  }
}

String _diagnosticTarget(Uri uri) {
  final parameters = <String>[];
  for (final entry in uri.queryParameters.entries) {
    final value = entry.key == 'search' || entry.key == 'category'
        ? '<redacted>'
        : entry.value.length > 80
        ? '${entry.value.substring(0, 80)}…'
        : entry.value;
    parameters.add('${entry.key}=$value');
  }
  final query = parameters.isEmpty ? '' : '?${parameters.join('&')}';
  return '${uri.host}${uri.path}$query';
}
