import 'dart:math' as math;

import '../models.dart';
import 'html_parsing_utils.dart';

final _qualityTextPattern = RegExp(r'(?<!\d)(\d{3,4})(?:p)?(?!\d)');
final _qualityUrlPattern = RegExp(
  r'(?:^|[/_-])(\d{3,4})p(?:[/_.-]|$)',
  caseSensitive: false,
);

class ParsedMediaDefinitions {
  const ParsedMediaDefinitions({
    required this.streams,
    required this.remoteUrls,
  });

  final List<VideoStream> streams;
  final List<String> remoteUrls;
}

/// Shared stream parser for `flashvars.mediaDefinitions`, shortie JSON, and
/// `/video/get_media` responses.
abstract final class MediaDefinitionParser {
  static ParsedMediaDefinitions parse(
    Object? rawDefinitions, {
    bool allowDirectMp4 = true,
  }) {
    if (rawDefinitions is! List) {
      return const ParsedMediaDefinitions(streams: [], remoteUrls: []);
    }

    final streams = <VideoStream>[];
    final remoteUrls = <String>[];
    final seenRemoteUrls = <String>{};

    for (final rawDefinition in rawDefinitions.whereType<Map>()) {
      final definition = Map<String, dynamic>.from(rawDefinition);
      final rawUrl = definition['videoUrl']?.toString() ?? '';
      final url = absoluteSiteUrl(rawUrl);
      if (url.isEmpty) continue;

      final rawFormat =
          definition['format']?.toString().trim().toLowerCase() ?? '';
      final isRemote =
          definition['remote'] == true ||
          url.contains('/get_media') ||
          (rawFormat == 'mp4' &&
              definition['quality'] is List &&
              !url.toLowerCase().contains('.mp4'));
      if (isRemote) {
        if (seenRemoteUrls.add(url)) remoteUrls.add(url);
        continue;
      }

      final isHls = rawFormat == 'hls' || url.contains('.m3u8');
      final isMp4 =
          rawFormat == 'mp4' ||
          (!isHls &&
              Uri.tryParse(url)?.path.toLowerCase().contains('.mp4') == true);
      if (!isHls && !(allowDirectMp4 && isMp4)) continue;

      final format = isHls ? 'hls' : 'mp4';
      final rawWidth = positiveInt(definition['width']) ?? 0;
      final rawHeight = positiveInt(definition['height']) ?? 0;
      final qualityField = definition['quality'];
      final qualityText = qualityField is List
          ? ''
          : qualityField?.toString() ?? '';

      // Derive the canonical quality tier (240p/480p/720p/1080p/2160p) from
      // explicit quality metadata or the shorter pixel side so portrait 9:16
      // videos (1080x1920) label as 1080p rather than 1920p, while preserving
      // exact width/height for aspectRatio framing.
      final qualityTier =
          positiveInt(qualityField) ??
          qualityFromText(qualityText) ??
          qualityFromStreamUrl(url) ??
          (rawWidth > 0 && rawHeight > 0
              ? math.min(rawWidth, rawHeight)
              : rawHeight);
      final frameHeight = rawHeight > 0 ? rawHeight : qualityTier;

      streams.add(
        VideoStream(
          url: url,
          quality: qualityTier > 0 ? '${qualityTier}p' : 'Авто',
          height: frameHeight,
          width: rawWidth,
          format: format,
          qualityRank: qualityTier,
        ),
      );
    }

    return ParsedMediaDefinitions(
      streams: deduplicateAndSort(streams),
      remoteUrls: List<String>.unmodifiable(remoteUrls),
    );
  }

  /// Parses a JSON array returned by `/video/get_media?...`.
  static List<VideoStream> parseRemoteResponse(String body) {
    final decoded = tryDecodeJson(body);
    if (decoded is List) {
      return parse(decoded, allowDirectMp4: true).streams;
    }
    if (decoded is Map && decoded['mediaDefinitions'] is List) {
      return parse(decoded['mediaDefinitions'], allowDirectMp4: true).streams;
    }
    return const [];
  }

  static List<VideoStream> deduplicateAndSort(Iterable<VideoStream> streams) {
    final unique = <String, VideoStream>{};
    for (final stream in streams) {
      final tier = stream.effectiveQuality;
      final qualityKey = tier > 0 ? '${tier}p' : 'auto';
      final formatKey = stream.isHls ? 'hls' : stream.format.toLowerCase();
      unique.putIfAbsent('$qualityKey:$formatKey', () => stream);
    }
    final sorted = unique.values.toList()..sort(compareStreams);
    return List<VideoStream>.unmodifiable(sorted);
  }

  /// Ascending by quality tier; at the same tier, MP4 precedes HLS so HLS
  /// sits at the top (highest default priority) while MP4 remains as fallback.
  static int compareStreams(VideoStream left, VideoStream right) {
    final byTier = left.effectiveQuality.compareTo(right.effectiveQuality);
    if (byTier != 0) return byTier;
    final leftPriority = left.isHls ? 1 : 0;
    final rightPriority = right.isHls ? 1 : 0;
    return leftPriority.compareTo(rightPriority);
  }

  static int? qualityFromText(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized == '4k' || normalized == 'uhd') return 2160;
    if (normalized == '2k' || normalized == 'qhd') return 1440;
    final match = _qualityTextPattern.firstMatch(normalized);
    return positiveInt(match?.group(1));
  }

  static int? qualityFromStreamUrl(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    final match = _qualityUrlPattern.firstMatch(path);
    return positiveInt(match?.group(1));
  }
}
