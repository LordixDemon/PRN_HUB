import 'dart:math' as math;

enum CatalogOrder {
  featured('featured', 'Для вас'),
  hottest('ht', 'Горячее'),
  newest('newest', 'Новое'),
  mostViewed('mostviewed', 'Популярное'),
  topRated('rating', 'Лучшее', period: 'monthly'),
  longest('lg', 'Длинные');

  const CatalogOrder(this.apiValue, this.label, {this.period});

  final String apiValue;
  final String label;
  final String? period;

  /// Orders supported by `/video/search` (search has no separate `ht` sort).
  static const List<CatalogOrder> searchOrders = [
    featured,
    newest,
    mostViewed,
    topRated,
    longest,
  ];

  bool get supportsPeriod => this == mostViewed || this == topRated;
}

enum CatalogPeriod {
  today('t', 'Сегодня', apiValue: 'daily'),
  week('w', 'Неделя', apiValue: 'weekly'),
  month('m', 'Месяц', apiValue: 'monthly'),
  year('y', 'Год', apiValue: 'yearly'),
  allTime('a', 'Всё время', apiValue: 'alltime');

  const CatalogPeriod(this.siteCode, this.label, {required this.apiValue});

  final String siteCode;
  final String label;
  final String apiValue;
}

enum CatalogProduction {
  all('', 'Все'),
  homemade('homemade', 'Домашнее'),
  professional('professional', 'Профи');

  const CatalogProduction(this.siteCode, this.label);

  final String siteCode;
  final String label;
}

enum CatalogDuration {
  any('Любая'),
  short('До 10 мин', maxMinutes: 10),
  medium('10–20 мин', minMinutes: 10, maxMinutes: 20),
  long('20–30 мин', minMinutes: 20, maxMinutes: 30),
  extraLong('30+ мин', minMinutes: 30);

  const CatalogDuration(this.label, {this.minMinutes, this.maxMinutes});

  final String label;
  final int? minMinutes;
  final int? maxMinutes;
}

class CreatorSummary {
  const CreatorSummary({
    required this.name,
    required this.pageUrl,
    this.avatarUrl = '',
    this.kind = '',
    this.verified = false,
  });

  factory CreatorSummary.fromStoredJson(Map<String, dynamic> json) {
    return CreatorSummary(
      name: _string(json['name']),
      pageUrl: _string(json['pageUrl']),
      avatarUrl: _string(json['avatarUrl']),
      kind: _string(json['kind']),
      verified: json['verified'] == true,
    );
  }

  final String name;
  final String pageUrl;
  final String avatarUrl;
  final String kind;

  /// The site's "verified" check next to the creator's name.
  final bool verified;

  bool get canOpen => name.isNotEmpty && pageUrl.isNotEmpty;

  Map<String, dynamic> toStoredJson() => {
    'name': name,
    'pageUrl': pageUrl,
    'avatarUrl': avatarUrl,
    'kind': kind,
    if (verified) 'verified': true,
  };
}

class VideoSummary {
  static const _unset = Object();

  const VideoSummary({
    required this.id,
    required this.title,
    required this.pageUrl,
    required this.thumbnailUrl,
    required this.duration,
    required this.views,
    required this.rating,
    required this.ratingCount,
    required this.publishDate,
    required this.tags,
    required this.categories,
    required this.performers,
    this.previewUrl,
    this.creator,
    this.isVr = false,
  });

  factory VideoSummary.fromWebmastersJson(Map<String, dynamic> json) {
    return VideoSummary(
      id: _string(json['video_id']),
      title: _string(json['title'], fallback: 'Без названия'),
      pageUrl: _string(json['url']),
      thumbnailUrl: _webmasterThumbnail(json),
      duration: _string(json['duration']),
      views: _integer(json['views']),
      rating: _decimal(json['rating']),
      ratingCount: _integer(json['ratings']),
      publishDate: _string(json['publish_date']),
      tags: _nestedNames(json['tags'], 'tag_name'),
      categories: _nestedNames(json['categories'], 'category'),
      performers: _nestedNames(json['pornstars'], 'pornstar_name'),
      previewUrl: _nullableString(json['segment']),
      creator: null,
    );
  }

  factory VideoSummary.fromStoredJson(Map<String, dynamic> json) {
    return VideoSummary(
      id: _string(json['id']),
      title: _string(json['title'], fallback: 'Без названия'),
      pageUrl: _string(json['pageUrl']),
      thumbnailUrl: _string(json['thumbnailUrl']),
      duration: _string(json['duration']),
      views: _integer(json['views']),
      rating: _decimal(json['rating']),
      ratingCount: _integer(json['ratingCount']),
      publishDate: _string(json['publishDate']),
      tags: _stringList(json['tags']),
      categories: _stringList(json['categories']),
      performers: _stringList(json['performers']),
      previewUrl: _nullableString(json['previewUrl']),
      creator: json['creator'] is Map
          ? CreatorSummary.fromStoredJson(
              Map<String, dynamic>.from(json['creator'] as Map),
            )
          : null,
      isVr: json['isVr'] == true,
    );
  }

  final String id;
  final String title;
  final String pageUrl;
  final String thumbnailUrl;
  final String duration;
  final int views;
  final double rating;
  final int ratingCount;
  final String publishDate;
  final List<String> tags;
  final List<String> categories;
  final List<String> performers;
  final String? previewUrl;
  final CreatorSummary? creator;
  final bool isVr;

  VideoSummary copyWith({
    String? id,
    String? title,
    String? pageUrl,
    String? thumbnailUrl,
    String? duration,
    int? views,
    double? rating,
    int? ratingCount,
    String? publishDate,
    List<String>? tags,
    List<String>? categories,
    List<String>? performers,
    Object? previewUrl = _unset,
    Object? creator = _unset,
    bool? isVr,
  }) {
    return VideoSummary(
      id: id ?? this.id,
      title: title ?? this.title,
      pageUrl: pageUrl ?? this.pageUrl,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      duration: duration ?? this.duration,
      views: views ?? this.views,
      rating: rating ?? this.rating,
      ratingCount: ratingCount ?? this.ratingCount,
      publishDate: publishDate ?? this.publishDate,
      tags: tags ?? this.tags,
      categories: categories ?? this.categories,
      performers: performers ?? this.performers,
      previewUrl: identical(previewUrl, _unset)
          ? this.previewUrl
          : previewUrl as String?,
      creator: identical(creator, _unset)
          ? this.creator
          : creator as CreatorSummary?,
      isVr: isVr ?? this.isVr,
    );
  }

  Map<String, dynamic> toStoredJson() => {
    'id': id,
    'title': title,
    'pageUrl': pageUrl,
    'thumbnailUrl': thumbnailUrl,
    'duration': duration,
    'views': views,
    'rating': rating,
    'ratingCount': ratingCount,
    'publishDate': publishDate,
    'tags': tags,
    'categories': categories,
    'performers': performers,
    'previewUrl': previewUrl,
    if (creator != null) 'creator': creator!.toStoredJson(),
    if (isVr) 'isVr': true,
  };
}

class VideoStream {
  const VideoStream({
    required this.url,
    required this.quality,
    required this.height,
    required this.format,
    this.width = 0,
    this.qualityRank = 0,
  });

  final String url;
  final String quality;

  /// Frame height in pixels (used with [width] for [aspectRatio]).
  final int height;
  final String format;
  final int width;

  /// Canonical quality tier (e.g. `1080` for both `1920x1080` and `1080x1920`).
  final int qualityRank;

  bool get isHls => format.toLowerCase() == 'hls' || url.contains('.m3u8');

  int get effectiveQuality {
    if (qualityRank > 0) return qualityRank;
    if (width > 0 && height > 0) return math.min(width, height);
    return height;
  }

  double get aspectRatio => width > 0 && height > 0 ? width / height : 0;
}

class VideoDetails {
  const VideoDetails({
    required this.summary,
    required this.streams,
    required this.posterUrl,
    required this.description,
    required this.creator,
    this.remoteMediaUrls = const [],
    this.relatedVideos = const [],
    this.tags = const [],
    this.categories = const [],
    this.performers = const [],
    this.performerProfiles = const [],
    this.hasIntro = false,
  });

  final VideoSummary summary;
  final List<VideoStream> streams;
  final String posterUrl;
  final String description;
  final CreatorSummary? creator;
  final List<String> remoteMediaUrls;
  final List<VideoSummary> relatedVideos;
  final List<String> tags;
  final List<String> categories;
  final List<String> performers;
  final List<CreatorSummary> performerProfiles;
  final bool hasIntro;

  String get uploader => creator?.name ?? '';

  VideoDetails copyWith({
    VideoSummary? summary,
    List<VideoStream>? streams,
    String? posterUrl,
    String? description,
    CreatorSummary? creator,
    List<String>? remoteMediaUrls,
    List<VideoSummary>? relatedVideos,
    List<String>? tags,
    List<String>? categories,
    List<String>? performers,
    List<CreatorSummary>? performerProfiles,
    bool? hasIntro,
  }) {
    return VideoDetails(
      summary: summary ?? this.summary,
      streams: streams ?? this.streams,
      posterUrl: posterUrl ?? this.posterUrl,
      description: description ?? this.description,
      creator: creator ?? this.creator,
      remoteMediaUrls: remoteMediaUrls ?? this.remoteMediaUrls,
      relatedVideos: relatedVideos ?? this.relatedVideos,
      tags: tags ?? this.tags,
      categories: categories ?? this.categories,
      performers: performers ?? this.performers,
      performerProfiles: performerProfiles ?? this.performerProfiles,
      hasIntro: hasIntro ?? this.hasIntro,
    );
  }
}

class CreatorProfile {
  const CreatorProfile({
    required this.creator,
    required this.description,
    required this.avatarUrl,
    required this.coverUrl,
    required this.videosUrl,
    this.photosUrl,
    this.shortsUrl,
    this.videoCount = 0,
    this.photoCount = 0,
    this.shortsCount = 0,
    this.embeddedShorts = const [],
  });

  final CreatorSummary creator;
  final String description;
  final String avatarUrl;
  final String coverUrl;
  final String videosUrl;
  final String? photosUrl;
  final String? shortsUrl;
  final int videoCount;
  final int photoCount;
  final int shortsCount;
  final List<VideoSummary> embeddedShorts;
}

class PhotoAlbumSummary {
  const PhotoAlbumSummary({
    required this.id,
    required this.title,
    required this.pageUrl,
    required this.coverUrl,
    required this.photoCount,
  });

  final String id;
  final String title;
  final String pageUrl;
  final String coverUrl;
  final int photoCount;
}

class PhotoItem {
  const PhotoItem({
    required this.id,
    required this.title,
    required this.pageUrl,
    required this.imageUrl,
    required this.thumbnailUrl,
  });

  final String id;
  final String title;
  final String pageUrl;
  final String imageUrl;
  final String thumbnailUrl;
}

class HistoryEntry {
  const HistoryEntry({
    required this.video,
    required this.openedAt,
    required this.positionSeconds,
  });

  factory HistoryEntry.fromJson(Map<String, dynamic> json) {
    return HistoryEntry(
      video: VideoSummary.fromStoredJson(
        Map<String, dynamic>.from(json['video'] as Map? ?? const {}),
      ),
      openedAt: DateTime.tryParse(_string(json['openedAt'])) ?? DateTime.now(),
      positionSeconds: _integer(json['positionSeconds']),
    );
  }

  final VideoSummary video;
  final DateTime openedAt;
  final int positionSeconds;

  HistoryEntry copyWith({DateTime? openedAt, int? positionSeconds}) {
    return HistoryEntry(
      video: video,
      openedAt: openedAt ?? this.openedAt,
      positionSeconds: positionSeconds ?? this.positionSeconds,
    );
  }

  Map<String, dynamic> toJson() => {
    'video': video.toStoredJson(),
    'openedAt': openedAt.toIso8601String(),
    'positionSeconds': positionSeconds,
  };
}

String compactViews(int value) {
  if (value >= 1000000000) {
    final digits = value >= 10000000000 ? 0 : 1;
    return '${(value / 1000000000).toStringAsFixed(digits)} млрд';
  }
  if (value >= 1000000) {
    final digits = value >= 10000000 ? 0 : 1;
    return '${(value / 1000000).toStringAsFixed(digits)} млн';
  }
  if (value >= 1000) {
    final digits = value >= 10000 ? 0 : 1;
    return '${(value / 1000).toStringAsFixed(digits)} тыс.';
  }
  return '$value';
}

final _trailingOneSuffix = RegExp(r'-1$');
final _dimensionToken = RegExp(r'^\d+d$');
final _numericRange = RegExp(r'^(\d+)-(\d+)$');
final _slugSeparators = RegExp(r'[-_\s]+');

/// Readable name for a catalog category slug, e.g. `60fps-1` → `60 FPS`,
/// `amateur-gay` → `Amateur · Gay`, `18-25` → `18–25`. The slug itself is
/// still what routes and filters use; this only changes what is shown.
String categoryLabel(String slug) {
  var value = slug.trim().toLowerCase();
  if (value.isEmpty) return slug;
  // The API disambiguates some names with a numeric suffix.
  value = value.replaceFirst(_trailingOneSuffix, '');

  String? segment;
  for (final suffix in const ['gay', 'lesbian', 'straight', 'trans']) {
    if (value.endsWith('-$suffix') && value.length > suffix.length + 1) {
      segment = suffix;
      value = value.substring(0, value.length - suffix.length - 1);
      break;
    }
  }

  const special = {
    '180': 'VR 180°',
    '360': 'VR 360°',
    '60fps': '60 FPS',
    'ai': 'AI',
    'asmr': 'ASMR',
    'bbc': 'BBC',
    'bbw': 'BBW',
    'bdsm': 'BDSM',
    'hd': 'HD',
    'joi': 'JOI',
    'milf': 'MILF',
    'pov': 'POV',
    'pse': 'PSE',
    'vr': 'VR',
  };
  String word(String part) {
    final known = special[part];
    if (known != null) return known;
    if (_dimensionToken.hasMatch(part)) return part.toUpperCase(); // 2d, 3d
    return part.isEmpty ? part : part[0].toUpperCase() + part.substring(1);
  }

  final range = _numericRange.firstMatch(value);
  final base = range != null
      ? '${range.group(1)}–${range.group(2)}'
      : value.split(_slugSeparators).map(word).join(' ');
  return segment == null ? base : '$base · ${word(segment)}';
}

/// Matches a category filter query against both raw slug and formatted label.
bool matchesCategoryFilter(String slug, String query) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  return slug.toLowerCase().contains(normalized) ||
      categoryLabel(slug).toLowerCase().contains(normalized);
}

/// One display format for durations from every source: `00:43` → `0:43`,
/// `01:18` → `1:18`, `0:05:10` → `5:10`, `105:28` → `1:45:28`, `1:02:03` stays.
/// Anything that is not a clock time is returned unchanged.
String compactDuration(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length < 2 || parts.length > 3) return raw.trim();
  final numbers = parts.map(int.tryParse).toList();
  if (numbers.any((n) => n == null || n < 0)) return raw.trim();
  final values = numbers.cast<int>();
  var hours = parts.length == 3 ? values[0] : 0;
  var minutes = values[values.length - 2];
  final seconds = values.last.toString().padLeft(2, '0');
  if (parts.length == 2 && minutes >= 60) {
    hours = minutes ~/ 60;
    minutes = minutes % 60;
  }
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds'
      : '$minutes:$seconds';
}

int durationToSeconds(String raw) {
  final parts = raw.trim().split(':').map(int.tryParse).toList();
  if (parts.any((item) => item == null)) return 0;
  if (parts.length == 3) {
    return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
  }
  if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
  return int.tryParse(raw.trim()) ?? 0;
}

/// "1,2 млн просмотров", "1 просмотр", "3 просмотра", "11 просмотров".
String viewsLabel(int value) {
  if (value >= 1000) return '${compactViews(value)} просмотров';
  final lastTwo = value % 100;
  final last = value % 10;
  final noun = lastTwo >= 11 && lastTwo <= 14
      ? 'просмотров'
      : last == 1
      ? 'просмотр'
      : last >= 2 && last <= 4
      ? 'просмотра'
      : 'просмотров';
  return '$value $noun';
}

String clockTime(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

String _string(Object? value, {String fallback = ''}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

String? _nullableString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

int _integer(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _decimal(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

List<String> _nestedNames(Object? value, String key) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((item) => _string(item[key]))
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return value
      .map(_string)
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

String _webmasterThumbnail(Map<String, dynamic> json) {
  final candidates = <String>[];
  final thumbs = json['thumbs'];
  if (thumbs is List) {
    for (final thumb in thumbs.whereType<Map>()) {
      final url = _string(thumb['src']);
      if (url.isNotEmpty && !candidates.contains(url)) candidates.add(url);
    }
  }
  for (final value in [json['thumb'], json['default_thumb']]) {
    final url = _string(value);
    if (url.isNotEmpty && !candidates.contains(url)) candidates.add(url);
  }
  if (candidates.isEmpty) return '';
  return candidates.firstWhere(
    (url) => Uri.tryParse(url)?.host == 'pix-fl.phncdn.com',
    orElse: () => candidates.first,
  );
}
