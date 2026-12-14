class PornhubClientException implements Exception {
  const PornhubClientException(
    this.message, {
    this.statusCode,
    this.offline = false,
  });

  final String message;

  /// HTTP status when the site answered with an error, otherwise `null`.
  final int? statusCode;

  /// The site could not be reached at all (no connection or timeout).
  final bool offline;

  @override
  String toString() => message;
}
