enum CatalogOrder {
  featured('featured', 'Для вас'),
  newest('newest', 'Новое'),
  mostViewed('mostviewed', 'Популярное'),
  topRated('rating', 'Лучшее', period: 'monthly');

  const CatalogOrder(this.apiValue, this.label, {this.period});

  final String apiValue;
  final String label;
  final String? period;
}

class CreatorSummary {
  const CreatorSummary({
    required this.name,
    required this.pageUrl,
    this.avatarUrl = '',
    this.kind = '',
  });

  factory CreatorSummary.fromStoredJson(Map<String, dynamic> json) {
    return CreatorSummary(
      name: _string(json['name']),
      pageUrl: _string(json['pageUrl']),
      avatarUrl: _string(json['avatarUrl']),
      kind: _string(json['kind']),
    );
  }

  final String name;
  final String pageUrl;
  final String avatarUrl;
  final String kind;

  bool get canOpen => name.isNotEmpty && pageUrl.isNotEmpty;

  Map<String, dynamic> toStoredJson() => {
    'name': name,
    'pageUrl': pageUrl,
    'avatarUrl': avatarUrl,
    'kind': kind,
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
  };
}

class VideoStream {
  const VideoStream({
    required this.url,
    required this.quality,
    required this.height,
    required this.format,
    this.width = 0,
  });

  final String url;
  final String quality;
  final int height;
  final String format;
  final int width;

  bool get isHls => format.toLowerCase() == 'hls' || url.contains('.m3u8');

  double get aspectRatio => width > 0 && height > 0 ? width / height : 0;
}

class VideoDetails {
  const VideoDetails({
    required this.summary,
    required this.streams,
    required this.posterUrl,
    required this.description,
    required this.creator,
  });

  final VideoSummary summary;
  final List<VideoStream> streams;
  final String posterUrl;
  final String description;
  final CreatorSummary? creator;

  String get uploader => creator?.name ?? '';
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
