import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import '../pornhub_exception.dart';
import 'html_parsing_utils.dart';
import 'media_definition_parser.dart';
import 'video_card_parser.dart';

final _flashvarsPattern = RegExp(r'var\s+flashvars_\d+\s*=\s*');
final _percentPattern = RegExp(r'(\d+(?:\.\d+)?)\s*%');

abstract final class VideoPageParser {
  /// Core `/video?c=<id>` category slugs so cold-start video opens resolve
  /// canonical English slugs even before `/webmasters/categories` is loaded.
  static const Map<int, String> defaultCategorySlugsById = {
    1: 'asian',
    2: 'orgy',
    3: 'amateur',
    4: 'big-ass',
    5: 'babe',
    6: 'bbw',
    7: 'big-dick',
    8: 'big-tits',
    9: 'blonde',
    10: 'bondage',
    11: 'brunette',
    12: 'celebrity',
    13: 'blowjob',
    14: 'bukkake',
    15: 'creampie',
    16: 'cumshot',
    17: 'ebony',
    18: 'fetish',
    19: 'fisting',
    20: 'handjob',
    21: 'hardcore',
    22: 'masturbation',
    23: 'toys',
    24: 'public',
    25: 'interracial',
    26: 'latina',
    27: 'lesbian',
    28: 'mature',
    29: 'milf',
    30: 'pornstar',
    31: 'reality',
    32: 'funny',
    33: 'striptease',
    35: 'anal',
    36: 'hentai',
    37: '18-25',
    38: 'hd-porn',
    40: 'bareback-gay',
    41: 'pov',
    42: 'red-head',
    43: 'vintage',
    48: 'asian-gay',
    49: 'twink-18',
    53: 'party',
    55: 'euro',
    57: 'compilation',
    58: 'big-dick-gay',
    59: 'small-tits',
    61: 'webcam',
    63: 'gay',
    65: 'threesome',
    67: 'rough-sex',
    68: 'college-18',
    69: 'squirt',
    72: 'double-penetration',
    73: 'popular-with-women',
    76: 'bisexual-male',
    78: 'massage',
    79: 'college-18-1',
    80: 'gangbang',
    81: 'role-play',
    83: 'transgender',
    86: 'cartoon',
    88: 'school-18',
    89: 'babysitter-18',
    90: 'casting',
    91: 'smoking',
    92: 'solo-male',
    93: 'feet',
    94: 'french',
    95: 'german',
    96: 'british',
    97: 'italian',
    98: 'arab',
    99: 'russian',
    100: 'czech',
    101: 'indian',
    102: 'brazilian',
    103: 'korean',
    104: 'vr',
    105: '60fps-1',
    106: 'virtual-reality-1',
    107: 'hd-porn-gay',
    108: 'interactive',
    111: 'japanese',
    115: 'exclusive',
    121: 'music',
    131: 'pussy-licking',
    138: 'verified-amateurs',
    139: 'verified-models',
    141: 'behind-the-scenes',
    181: 'old-young-18',
    201: 'parody',
    211: 'pissing',
    221: 'sfw',
    231: 'described-video',
    241: 'cosplay',
    242: 'cuckold',
    252: 'amateur-gay',
    444: 'step-fantasy',
    482: 'verified-couples',
    492: 'solo-female',
    502: 'female-orgasm',
    512: 'muscular-men',
    522: 'romantic',
    532: 'scissoring',
    542: 'strap-on',
    562: 'tattooed-women',
    572: 'trans-with-girl',
    582: 'trans-with-guy',
    592: 'fingering',
    602: 'trans-male',
    612: '360-1',
    622: '180-1',
    632: '2d',
    642: '3d',
    702: 'pov-1',
    712: 'uncensored',
    722: 'uncensored-1',
    732: 'closed-captions',
    761: 'ffm',
    771: 'fmm',
    881: 'gaming',
    891: 'podcast',
    921: 'reaction',
    1311: 'deepthroat',
    1351: 'sapphic',
    2361: 'wet-pussy',
    2371: 'black',
    2381: 'lipstick',
    2391: 'real-couples',
    2401: 'queer',
    2411: 'golden-shower',
    2421: 'ai',
    2441: 'ai-straight',
    2451: 'anal-gay',
  };
  static VideoDetails parse(
    VideoSummary summary,
    String source, {
    Map<int, String> categorySlugById = const {},
  }) {
    final flashJson = extractFlashvarsJson(source);
    Map<String, dynamic> flash = const {};
    if (flashJson != null) {
      final decoded = tryDecodeJson(flashJson);
      if (decoded is Map) flash = Map<String, dynamic>.from(decoded);
    }

    final parsedMedia = MediaDefinitionParser.parse(flash['mediaDefinitions']);
    final streams = List<VideoStream>.of(parsedMedia.streams);
    final remoteUrls = parsedMedia.remoteUrls;

    final document = html_parser.parse(source);
    Map<String, dynamic> videoObject = const {};
    for (final script in document.querySelectorAll(
      'script[type="application/ld+json"]',
    )) {
      final text = script.text.trim();
      if (text.isEmpty) continue;
      final decoded = tryDecodeJson(text);
      final found = _findVideoObject(decoded);
      if (found != null) {
        videoObject = found;
        break;
      }
    }

    if (streams.isEmpty) {
      final contentUrl = absoluteSiteUrl(
        videoObject['contentUrl']?.toString() ?? '',
      );
      if (contentUrl.isNotEmpty) {
        streams.add(
          VideoStream(
            url: contentUrl,
            quality: 'Авто',
            height: 0,
            format: contentUrl.contains('.m3u8') ? 'hls' : 'mp4',
          ),
        );
      }
    }

    final sortedStreams = MediaDefinitionParser.deduplicateAndSort(streams);
    if (sortedStreams.isEmpty && remoteUrls.isEmpty) {
      throw const PornhubClientException(
        'Не удалось получить поток этого ролика. Возможно, он удалён или недоступен в вашем регионе.',
      );
    }

    final posterUrl = absoluteSiteUrl(
      firstText([
        flash['image_url'],
        _thumbnailFromJsonLd(videoObject['thumbnailUrl']),
        summary.thumbnailUrl,
      ]),
    );
    final rawDescription = decodeHtmlText(
      firstText([
        videoObject['description'],
        document
            .querySelector('meta[name="description"]')
            ?.attributes['content'],
      ]),
    );
    final description = _isSeoBoilerplateDescription(rawDescription)
        ? ''
        : rawDescription;
    final title = decodeHtmlText(
      firstText([flash['video_title'], videoObject['name'], summary.title]),
    );
    final creator = _creatorFromVideoPage(
      document,
      videoObject,
      flash,
      fallback: summary.creator,
    );
    final relatedVideos = VideoCardParser.parseDocument(
      document,
      'ul#relatedVideos > li[data-video-vkey], '
      'ul#relatedVideosListing > li[data-video-vkey]',
    ).where((video) => video.id != summary.id).toList(growable: false);
    final tags = _extractTags(document);
    final categories = _extractCategories(
      document,
      categorySlugById: categorySlugById,
    );
    final performerProfiles = _extractPerformerProfiles(document, videoObject);
    final performers = performerProfiles
        .map((profile) => profile.name)
        .toList(growable: false);
    final stats = _extractStats(document, videoObject);
    final flashDuration = positiveInt(flash['video_duration']);
    final parsedDuration = flashDuration != null
        ? clockText('$flashDuration')
        : isoDurationToClock(videoObject['duration']?.toString() ?? '');
    final parsedPublishDate = firstText([
      videoObject['uploadDate'],
      videoObject['datePublished'],
    ]);
    final isVr =
        summary.isVr ||
        flash['isVR'] == true ||
        (parseInt(flash['isVR']) ?? 0) > 0;

    return VideoDetails(
      summary: summary.copyWith(
        title: title.isEmpty ? summary.title : title,
        duration: summary.duration.isNotEmpty
            ? summary.duration
            : parsedDuration,
        views: summary.views > 0 ? summary.views : stats.views,
        rating: summary.rating > 0 ? summary.rating : stats.rating,
        ratingCount: summary.ratingCount > 0
            ? summary.ratingCount
            : stats.ratingCount,
        publishDate: summary.publishDate.isNotEmpty
            ? summary.publishDate
            : parsedPublishDate,
        tags: summary.tags.isNotEmpty ? summary.tags : tags,
        categories: summary.categories.isNotEmpty
            ? summary.categories
            : categories,
        performers: summary.performers.isNotEmpty
            ? summary.performers
            : performers,
        creator: creator ?? summary.creator,
        isVr: isVr,
      ),
      streams: sortedStreams,
      posterUrl: posterUrl.isEmpty ? summary.thumbnailUrl : posterUrl,
      description: description,
      creator: creator,
      remoteMediaUrls: remoteUrls,
      relatedVideos: List<VideoSummary>.unmodifiable(relatedVideos),
      tags: List<String>.unmodifiable(tags),
      categories: List<String>.unmodifiable(categories),
      performers: List<String>.unmodifiable(performers),
      performerProfiles: List<CreatorSummary>.unmodifiable(performerProfiles),
    );
  }

  static String? extractFlashvarsJson(String source) {
    final assignment = _flashvarsPattern.firstMatch(source);
    if (assignment == null) return null;
    final start = source.indexOf('{', assignment.end);
    if (start == -1) return null;
    return extractBalancedObject(source, start);
  }

  static Map<String, dynamic>? _findVideoObject(Object? node) {
    if (node is Map) {
      final map = Map<String, dynamic>.from(node);
      final type = map['@type'];
      if (type == 'VideoObject' ||
          (type is List &&
              type.map((item) => '$item').contains('VideoObject'))) {
        return map;
      }
      final graph = map['@graph'];
      final nested = _findVideoObject(graph);
      if (nested != null) return nested;
    } else if (node is List) {
      for (final item in node) {
        final found = _findVideoObject(item);
        if (found != null) return found;
      }
    }
    return null;
  }

  static bool _inExcludedSection(html_dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      final tag = node.localName;
      if (tag == 'header' || tag == 'nav' || tag == 'footer') return true;
      final marker = '${node.className} ${node.id}'.toLowerCase();
      if (marker.contains('comment') ||
          marker.contains('relatedvideos') ||
          marker.contains('headersubmenu') ||
          marker.contains('dropdown')) {
        return true;
      }
    }
    return false;
  }

  static List<String> _extractTags(html_dom.Document document) {
    final originalSeen = <String>{};
    final originalTags = <String>[];
    final translatedSeen = <String>{};
    final translatedTags = <String>[];
    for (final link in document.querySelectorAll(
      'a.isTag, .tagsWrapper a[href*="/video/search?search="], '
      '.videoCtaPill a[data-label="tag"]',
    )) {
      if (_inExcludedSection(link)) continue;
      final raw = decodeHtmlText(link.text).trim();
      final text = raw.isNotEmpty
          ? raw
          : Uri.tryParse(
                  absoluteSiteUrl(link.attributes['href'] ?? ''),
                )?.queryParameters['search']?.trim() ??
                '';
      if (text.isEmpty || text.length > 80) continue;
      final isTranslated =
          link.attributes['data-translated'] == 'translated-tags';
      if (isTranslated) {
        if (translatedSeen.add(text.toLowerCase())) translatedTags.add(text);
      } else {
        if (originalSeen.add(text.toLowerCase())) originalTags.add(text);
      }
    }
    return originalTags.isNotEmpty ? originalTags : translatedTags;
  }

  static List<String> _extractCategories(
    html_dom.Document document, {
    required Map<int, String> categorySlugById,
  }) {
    final seen = <String>{};
    final categories = <String>[];
    for (final link in document.querySelectorAll(
      '.categoriesWrapper a[href], .videoCtaPill a[data-label="category"], '
      '.videoCtaPill a[href^="/categories/"], .videoCtaPill a[href^="/video?c="], '
      '.videoCtaPill a[href^="/gay/video?c="], '
      '.video-info-row a[href^="/categories/"], .video-info-row a[href^="/video?c="], '
      '.video-info-row a[href^="/gay/video?c="]',
    )) {
      if (_inExcludedSection(link)) continue;
      final href = absoluteSiteUrl(link.attributes['href'] ?? '');
      final uri = Uri.tryParse(href);
      if (uri == null) continue;
      String candidate = '';
      if (uri.path == '/hd') {
        candidate = 'hd-porn';
      } else if (uri.pathSegments.length >= 2 &&
          uri.pathSegments.first.toLowerCase() == 'categories') {
        candidate = Uri.decodeComponent(uri.pathSegments[1]).trim();
      } else if ((uri.path == '/video' || uri.path == '/gay/video') &&
          uri.queryParameters.containsKey('c')) {
        final id = positiveInt(uri.queryParameters['c']);
        final slug = id == null
            ? null
            : (categorySlugById[id] ?? defaultCategorySlugsById[id]);
        if (slug != null && slug.isNotEmpty) {
          candidate = slug;
        } else {
          candidate = firstText([
            link.attributes['data-category-slug'],
            decodeHtmlText(link.text),
          ]);
        }
      } else {
        candidate = decodeHtmlText(link.text).trim();
      }
      if (candidate.isEmpty || candidate.length > 60) continue;
      if (seen.add(candidate.toLowerCase())) categories.add(candidate);
    }
    return categories;
  }

  static bool _isSeoBoilerplateDescription(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty || !lower.contains('pornhub')) return false;
    return lower.startsWith('смотрите ') ||
        lower.startsWith('смотреть ') ||
        lower.startsWith('watch ') ||
        lower.contains('лучшем сайте с') ||
        lower.contains('best hardcore porn site') ||
        lower.contains('pornhub.com');
  }

  static ({int views, double rating, int ratingCount}) _extractStats(
    html_dom.Document document,
    Map<String, dynamic> videoObject,
  ) {
    var views = 0;
    var likes = 0;
    var dislikes = 0;
    final stats = videoObject['interactionStatistic'];
    final entries = stats is List ? stats : (stats is Map ? [stats] : const []);
    for (final entry in entries.whereType<Map>()) {
      final rawType = entry['interactionType'];
      final type =
          (rawType is Map ? rawType['@type'] : rawType)
              ?.toString()
              .toLowerCase() ??
          '';
      final rawCount = entry['userInteractionCount'];
      final count =
          parseInt(rawCount) ?? parseCompactNumber(rawCount?.toString() ?? '');
      if (count <= 0) continue;
      if (type.contains('watchaction')) {
        views = count;
      } else if (type.contains('likeaction') && !type.contains('dislike')) {
        likes = count;
      } else if (type.contains('dislikeaction')) {
        dislikes = count;
      }
    }
    if (likes > 0 && dislikes == 0) {
      final downText =
          document
              .querySelector('.votesDown, .dislikeCount, .dislikes')
              ?.text
              .trim() ??
          '';
      dislikes = parseCompactNumber(downText);
    }
    var rating = 0.0;
    var ratingCount = 0;
    if (likes > 0 && dislikes > 0) {
      ratingCount = likes + dislikes;
      rating = (likes * 100) / ratingCount;
    } else {
      final domPercent =
          document
              .querySelector('.percent, .ratingPercent, .votesRatio')
              ?.text
              .trim() ??
          '';
      final match = _percentPattern.firstMatch(domPercent);
      final parsedPercent = double.tryParse(match?.group(1) ?? '');
      if (parsedPercent != null && parsedPercent > 0 && parsedPercent <= 100) {
        rating = parsedPercent;
        ratingCount = likes;
      }
    }
    return (views: views, rating: rating, ratingCount: ratingCount);
  }

  static List<CreatorSummary> _extractPerformerProfiles(
    html_dom.Document document,
    Map<String, dynamic> videoObject,
  ) {
    final indexByKey = <String, int>{};
    final performers = <CreatorSummary>[];
    void addPerformer(
      String rawName, {
      String pageUrl = '',
      String avatarUrl = '',
      bool verified = false,
    }) {
      final name = decodeHtmlText(rawName).trim();
      if (name.isEmpty || name.length > 80) return;
      final normalizedUrl = absoluteSiteUrl(pageUrl);
      final key = name.toLowerCase();
      final existingIndex = indexByKey[key];
      if (existingIndex != null) {
        final existing = performers[existingIndex];
        if (!existing.canOpen && normalizedUrl.isNotEmpty) {
          performers[existingIndex] = CreatorSummary(
            name: existing.name,
            pageUrl: normalizedUrl,
            avatarUrl: existing.avatarUrl.isNotEmpty
                ? existing.avatarUrl
                : avatarUrl,
            kind: creatorKind(normalizedUrl),
            verified: existing.verified || verified,
          );
        }
        return;
      }
      indexByKey[key] = performers.length;
      performers.add(
        CreatorSummary(
          name: name,
          pageUrl: normalizedUrl,
          avatarUrl: avatarUrl,
          kind: creatorKind(normalizedUrl),
          verified: verified,
        ),
      );
    }

    for (final link in document.querySelectorAll(
      '.pornstarsWrapper a[href^="/pornstar/"], '
      '.pornstarsWrapper a[href^="/model/"], '
      '.videoCtaPill a[data-label="pornstar"], '
      '.videoCtaPill a[href^="/pornstar/"], '
      '.videoCtaPill a[href^="/model/"], '
      '.video-info-row a[href^="/pornstar/"], '
      '.video-info-row a[href^="/model/"]',
    )) {
      if (_inExcludedSection(link)) continue;
      final href = link.attributes['href'] ?? '';
      addPerformer(
        firstText([link.attributes['data-mxptext'], link.text]),
        pageUrl: href,
        avatarUrl: imageUrl(link.querySelector('img')),
        verified:
            link.querySelector(VideoCardParser.verifiedBadgeSelector) != null,
      );
    }

    final actors = videoObject['actor'];
    if (actors is List) {
      for (final actor in actors) {
        if (actor is Map) {
          addPerformer(
            actor['name']?.toString() ?? '',
            pageUrl: actor['url']?.toString() ?? '',
          );
        } else if (actor is String) {
          addPerformer(actor);
        }
      }
    } else if (actors is Map) {
      addPerformer(
        actors['name']?.toString() ?? '',
        pageUrl: actors['url']?.toString() ?? '',
      );
    }

    return performers;
  }

  static String _thumbnailFromJsonLd(Object? value) {
    if (value is List && value.isNotEmpty) return value.first.toString();
    return value?.toString() ?? '';
  }

  static String _authorName(Object? author) {
    if (author is Map) return author['name']?.toString().trim() ?? '';
    if (author is List && author.isNotEmpty && author.first is Map) {
      return (author.first as Map)['name']?.toString().trim() ?? '';
    }
    return '';
  }

  static String _authorUrl(Object? author) {
    if (author is Map) return author['url']?.toString().trim() ?? '';
    if (author is List && author.isNotEmpty && author.first is Map) {
      return (author.first as Map)['url']?.toString().trim() ?? '';
    }
    return '';
  }

  static String _authorImage(Object? author) {
    if (author is Map) {
      return firstText([
        author['image'],
        author['logo'],
        author['thumbnailUrl'],
      ]);
    }
    if (author is List && author.isNotEmpty && author.first is Map) {
      return _authorImage(author.first);
    }
    return '';
  }

  static CreatorSummary? _creatorFromVideoPage(
    html_dom.Document document,
    Map<String, dynamic> videoObject,
    Map<String, dynamic> flash, {
    CreatorSummary? fallback,
  }) {
    final rawAuthor = videoObject['author'];
    var name = firstText([
      _authorName(rawAuthor),
      flash['userName'],
      flash['username'],
      fallback?.name,
    ]);
    var pageUrl = absoluteSiteUrl(
      firstText([
        _authorUrl(rawAuthor),
        flash['userUrl'],
        flash['userLink'],
        fallback?.pageUrl,
      ]),
    );
    var avatarUrl = absoluteSiteUrl(
      firstText([
        _authorImage(rawAuthor),
        flash['userAvatar'],
        fallback?.avatarUrl,
      ]),
    );

    // Comment authors use the same username markup; one of them used to be
    // taken as the video's creator.
    bool inComments(html_dom.Element element) {
      for (var node = element.parent; node != null; node = node.parent) {
        final marker = '${node.className} ${node.id}'.toLowerCase();
        if (marker.contains('comment')) return true;
      }
      return false;
    }

    final candidates = document
        .querySelectorAll(
          'a.uploaderLink, #videoUploaderBlock a[href], '
          '.videoUploaderBlock a[href], .usernameBadgesWrapper a[href], '
          '.video-detailed-info a[href^="/model/"], '
          '.video-detailed-info a[href^="/pornstar/"], '
          '.video-detailed-info a[href^="/channels/"], '
          '.video-detailed-info a[href^="/users/"]',
        )
        .where((candidate) => !inComments(candidate))
        .toList();
    String pathOf(String url) => Uri.tryParse(url)?.path ?? '';
    final knownPath = pathOf(pageUrl);
    html_dom.Element? selected;
    final normalizedName = name.toLowerCase();
    if (normalizedName.isNotEmpty) {
      for (final candidate in candidates) {
        if (candidate.text.trim().toLowerCase() == normalizedName) {
          selected = candidate;
          break;
        }
      }
    }
    if (selected == null && knownPath.isNotEmpty) {
      for (final candidate in candidates) {
        final href = absoluteSiteUrl(candidate.attributes['href'] ?? '');
        if (pathOf(href) == knownPath && candidate.text.trim().isNotEmpty) {
          selected = candidate;
          break;
        }
      }
    }
    // Without a name from the page data, the first uploader link is the
    // best remaining guess; with one, a stranger's link would replace it.
    if (selected == null && name.isEmpty) selected = candidates.firstOrNull;
    if (selected != null) {
      name = firstText([selected.text, name]);
      final candidateUrl = absoluteSiteUrl(selected.attributes['href'] ?? '');
      if (creatorKind(candidateUrl).isNotEmpty) pageUrl = candidateUrl;
      avatarUrl = firstText([
        imageUrl(selected.querySelector('img')),
        imageUrl(selected.parent?.querySelector('img')),
        avatarUrl,
      ]);
    }
    // The avatar sits on an image-only link to the same profile.
    final creatorPath = pathOf(pageUrl);
    if (avatarUrl.isEmpty && creatorPath.isNotEmpty) {
      for (final link in document.querySelectorAll('a[href]')) {
        final href = absoluteSiteUrl(link.attributes['href'] ?? '');
        if (pathOf(href) != creatorPath || inComments(link)) continue;
        final image = imageUrl(link.querySelector('img'));
        if (image.isNotEmpty) {
          avatarUrl = image;
          break;
        }
      }
    }

    var verified = fallback?.verified ?? false;
    if (!verified && selected != null) {
      final uploaderScope =
          selected.parent?.parent ?? selected.parent ?? selected;
      if (!inComments(uploaderScope) &&
          uploaderScope.querySelector(VideoCardParser.verifiedBadgeSelector) !=
              null) {
        verified = true;
      }
    }
    if (!verified) {
      for (final badge in document.querySelectorAll(
        '#videoUploaderBlock .verified-icon, '
        '#videoUploaderBlock .ph-icon-badge-verified, '
        '#videoUploaderBlock .verifiedIcon, '
        '#videoUploaderBlock .producer-icon, '
        '.videoUploaderBlock .verified-icon, '
        '.videoUploaderBlock .ph-icon-badge-verified, '
        '.video-detailed-info .usernameBadgesWrapper .verified-icon, '
        '.video-detailed-info .usernameBadgesWrapper .ph-icon-badge-verified, '
        '.video-detailed-info .producer-icon',
      )) {
        if (!inComments(badge)) {
          verified = true;
          break;
        }
      }
    }

    if (name.isEmpty) return null;
    return CreatorSummary(
      name: name,
      pageUrl: pageUrl,
      avatarUrl: avatarUrl,
      kind: creatorKind(pageUrl),
      verified: verified,
    );
  }
}
