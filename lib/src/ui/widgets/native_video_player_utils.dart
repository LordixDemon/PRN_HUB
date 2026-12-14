import '../../core/error_sanitizer.dart';
import '../../data/models.dart';

VideoStream selectDefaultVideoStream(List<VideoStream> streams) {
  if (streams.isEmpty) {
    throw ArgumentError.value(streams, 'streams', 'must not be empty');
  }
  return streams.reduce((best, candidate) {
    final bestTier = best.effectiveQuality;
    final candidateTier = candidate.effectiveQuality;
    if (candidateTier != bestTier) {
      return candidateTier > bestTier ? candidate : best;
    }
    if (candidate.isHls && !best.isHls) return candidate;
    if (!candidate.isHls && best.isHls) return best;
    return candidate;
  });
}

/// Preferred stream first, then same-tier alternates (e.g. MP4 fallback), then
/// lower qualities descending (HLS before MP4), then any higher qualities.
List<VideoStream> streamFallbackOrder(
  VideoStream preferred,
  List<VideoStream> streams,
) {
  final byUrl = <String, VideoStream>{
    for (final stream in streams) stream.url: stream,
    preferred.url: preferred,
  };
  final rest = byUrl.values
      .where((stream) => stream.url != preferred.url)
      .toList(growable: false);
  final preferredTier = preferred.effectiveQuality;

  int formatPriority(VideoStream s) => s.isHls ? 0 : 1;

  final sameTier =
      rest.where((stream) => stream.effectiveQuality == preferredTier).toList()
        ..sort((a, b) => formatPriority(a).compareTo(formatPriority(b)));
  final lower =
      rest.where((stream) => stream.effectiveQuality < preferredTier).toList()
        ..sort((a, b) {
          final byTier = b.effectiveQuality.compareTo(a.effectiveQuality);
          return byTier != 0
              ? byTier
              : formatPriority(a).compareTo(formatPriority(b));
        });
  final higher =
      rest.where((stream) => stream.effectiveQuality > preferredTier).toList()
        ..sort((a, b) {
          final byTier = a.effectiveQuality.compareTo(b.effectiveQuality);
          return byTier != 0
              ? byTier
              : formatPriority(a).compareTo(formatPriority(b));
        });
  return [preferred, ...sameTier, ...lower, ...higher];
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

String streamOptionLabel(VideoStream stream, List<VideoStream> allStreams) {
  final hasDuplicateQuality = allStreams.any(
    (other) => other.url != stream.url && other.quality == stream.quality,
  );
  if (!hasDuplicateQuality) return stream.quality;
  final tag = stream.isHls ? 'HLS' : stream.format.toUpperCase();
  return '${stream.quality} ($tag)';
}

String sanitizePlayerError(Object error) => sanitizeError(error);
