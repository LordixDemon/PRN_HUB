part of '../pornhub_client.dart';

final class _SiteHttpSession {
  _SiteHttpSession(
    this._http,
    this._record, {
    required Map<String, String> refreshHeaders,
  }) : _refreshHeaders = Map.unmodifiable(refreshHeaders);

  final http.Client _http;
  final NetworkLogWriter _record;
  final Map<String, String> _refreshHeaders;
  final _cookies = <String, String>{};
  var _requestSequence = 0;

  Future<http.Response> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    final target = SiteProfile.canonicalize(uri);
    final requestId = ++_requestSequence;

    for (var attempt = 1; attempt <= 2; attempt++) {
      final stopwatch = Stopwatch()..start();
      _record(
        'HTTP #$requestId start attempt=$attempt '
        'target=${_diagnosticTarget(target)} cookies=${_cookies.length}',
      );
      try {
        final response = await _http
            .get(target, headers: _requestHeaders(headers, retry: attempt > 1))
            .timeout(const Duration(seconds: 25));
        stopwatch.stop();
        _captureCookies(response);
        _record(
          'HTTP #$requestId response attempt=$attempt '
          'status=${response.statusCode} ms=${stopwatch.elapsedMilliseconds} '
          'server=${response.headers['server'] ?? '-'} '
          'retry_after=${response.headers['retry-after'] ?? '-'} '
          'cookies=${_cookies.length}',
        );

        if (response.statusCode >= 200 && response.statusCode < 300) {
          return response;
        }
        if (attempt == 1 && _isRetryable(response.statusCode)) {
          if (response.statusCode == 403) await _refreshSession(requestId);
          continue;
        }
        throw PornhubClientException(_statusMessage(response.statusCode));
      } on PornhubClientException {
        rethrow;
      } catch (error) {
        stopwatch.stop();
        _record(
          'HTTP #$requestId failure attempt=$attempt '
          'ms=${stopwatch.elapsedMilliseconds} error=${_safeError(error)}',
        );
        if (attempt == 1) continue;
      }
    }

    throw const PornhubClientException(
      'Не удалось связаться с сайтом. Проверьте интернет и повторите.',
    );
  }

  Map<String, String> _requestHeaders(
    Map<String, String> headers, {
    required bool retry,
  }) {
    final cookieHeader = _cookies.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
    return {
      'User-Agent': SiteProfile.userAgent,
      'Accept-Language': SiteProfile.acceptLanguage,
      'DNT': '1',
      if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
      ...headers,
      if (retry) ...{'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
    };
  }

  void _captureCookies(http.Response response) {
    final raw = response.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;

    final cookiePattern = RegExp(
      r"(?:^|,\s*)([!#$%&'*+\-.^_`|~0-9A-Za-z]+)=([^;,]*)",
    );
    for (final match in cookiePattern.allMatches(raw)) {
      final name = match.group(1)!;
      final value = match.group(2)!.trim();
      if (value.isEmpty) {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
    while (_cookies.length > 32) {
      _cookies.remove(_cookies.keys.first);
    }
  }

  Future<void> _refreshSession(int requestId) async {
    final uri = Uri.https(SiteProfile.host, '/');
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _http
          .get(uri, headers: _requestHeaders(_refreshHeaders, retry: true))
          .timeout(const Duration(seconds: 15));
      stopwatch.stop();
      _captureCookies(response);
      _record(
        'HTTP #$requestId session_refresh status=${response.statusCode} '
        'ms=${stopwatch.elapsedMilliseconds} cookies=${_cookies.length}',
      );
    } catch (error) {
      stopwatch.stop();
      _record(
        'HTTP #$requestId session_refresh_failure '
        'ms=${stopwatch.elapsedMilliseconds} error=${_safeError(error)}',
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
