final _urlPattern = RegExp(r'https?://[^\s]+');
final _secretParamPattern = RegExp(
  r'(token|sig|auth|s|hash)=[^&\s]+',
  caseSensitive: false,
);
final _whitespacePattern = RegExp(r'\s+');

/// Strips URLs, signed query tokens, and excess whitespace from diagnostic logs.
String sanitizeError(Object error) {
  var text = error
      .toString()
      .replaceAll(_urlPattern, '<url>')
      .replaceAll(_secretParamPattern, r'$1=<redacted>')
      .replaceAll(_whitespacePattern, ' ')
      .trim();
  if (text.length > 220) text = '${text.substring(0, 220)}…';
  return '${error.runtimeType}: $text';
}
