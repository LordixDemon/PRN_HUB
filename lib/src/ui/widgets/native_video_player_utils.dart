import '../../data/models.dart';

VideoStream selectDefaultVideoStream(List<VideoStream> streams) {
  if (streams.isEmpty) {
    throw ArgumentError.value(streams, 'streams', 'must not be empty');
  }
  return streams.reduce(
    (best, candidate) => candidate.height >= best.height ? candidate : best,
  );
}

String describeVideoStream(VideoStream stream) {
  final uri = Uri.tryParse(stream.url);
  final host = uri?.host.isNotEmpty == true ? uri!.host : '-';
  final endpoint = uri?.pathSegments.isNotEmpty == true
      ? uri!.pathSegments.last
      : '-';
  return 'host=$host endpoint=$endpoint quality=${stream.quality} '
      'format=${stream.format}';
}

String sanitizePlayerError(Object error) {
  var text = error
      .toString()
      .replaceAll(RegExp(r'https?://[^\s]+'), '<url>')
      .replaceAll(
        RegExp(r'(token|sig|auth)=[^&\s]+', caseSensitive: false),
        r'$1=<redacted>',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.length > 220) text = '${text.substring(0, 220)}…';
  return '${error.runtimeType}: $text';
}
