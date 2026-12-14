import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import 'html_parsing_utils.dart';
import 'video_card_parser.dart';

final _includedCategoryIdPattern = RegExp(r'^includedCats_(\d+)$');
final _trailingNumericDisambiguator = RegExp(r'-[12]$');
final _digitsOnlySlug = RegExp(r'^\d+$');

class ParsedCatalogPage {
  const ParsedCatalogPage({
    required this.videos,
    required this.emptySearch,
    required this.redirectedToSearch,
    required this.relatedTags,
    required this.supportedSearchCategoryIds,
  });

  final List<VideoSummary> videos;
  final bool emptySearch;
  final bool redirectedToSearch;
  final List<String> relatedTags;
  final Set<int> supportedSearchCategoryIds;
}

abstract final class CatalogPageParser {
  static const browseVideoSelector =
      'ul.browseVideo-tabSplit > li[data-video-vkey]';
  static const browseVideoSelectors = <String>[
    'ul.browseVideo-tabSplit > li[data-video-vkey]',
    'ul#videoCategory > li[data-video-vkey]',
    'ul#singleFeedSection > li[data-video-vkey]',
    'ul.videoList.clearfix:not(.scrollable) > li[data-video-vkey]',
  ];
  static const searchVideoSelector =
      'ul#videoListSearchResults > li[data-video-vkey]';
  static const searchVideoSelectors = <String>[
    'ul#videoListSearchResults > li[data-video-vkey]',
    'ul#videoSearchResult > li[data-video-vkey]',
  ];

  static ParsedCatalogPage parse(
    String source, {
    required String selector,
    required bool search,
    String? currentCategory,
  }) {
    final document = html_parser.parse(source);
    final relatedTags = _extractRelatedTags(
      document,
      currentCategory: currentCategory,
    );
    final supportedSearchCategoryIds = search
        ? _extractSupportedSearchCategoryIds(document)
        : const <int>{};

    final candidates = <String>[
      selector,
      ...(search ? searchVideoSelectors : browseVideoSelectors),
    ];
    var videos = const <VideoSummary>[];
    final tried = <String>{};
    for (final candidate in candidates) {
      if (!tried.add(candidate)) continue;
      final parsed = VideoCardParser.parseDocument(document, candidate);
      if (parsed.isNotEmpty) {
        videos = parsed;
        break;
      }
    }
    if (videos.isNotEmpty) {
      return ParsedCatalogPage(
        videos: videos,
        emptySearch: false,
        redirectedToSearch: false,
        relatedTags: relatedTags,
        supportedSearchCategoryIds: supportedSearchCategoryIds,
      );
    }

    if (!search) {
      var redirected = const <VideoSummary>[];
      for (final candidate in searchVideoSelectors) {
        final parsed = VideoCardParser.parseDocument(document, candidate);
        if (parsed.isNotEmpty) {
          redirected = parsed;
          break;
        }
      }
      return ParsedCatalogPage(
        videos: redirected,
        emptySearch: false,
        redirectedToSearch: redirected.isNotEmpty,
        relatedTags: relatedTags,
        supportedSearchCategoryIds: supportedSearchCategoryIds,
      );
    }

    final results =
        document.querySelector('ul#videoListSearchResults') ??
        document.querySelector('ul#videoSearchResult');
    if (results == null) {
      // Search queries like `search=gay` can 301-redirect to a browse landing
      // page (`/gayporn`) that renders browse lists instead of search lists.
      for (final candidate in browseVideoSelectors) {
        final parsed = VideoCardParser.parseDocument(document, candidate);
        if (parsed.isNotEmpty) {
          return ParsedCatalogPage(
            videos: parsed,
            emptySearch: false,
            redirectedToSearch: false,
            relatedTags: relatedTags,
            supportedSearchCategoryIds: supportedSearchCategoryIds,
          );
        }
      }
    }
    return ParsedCatalogPage(
      videos: videos,
      emptySearch:
          results != null && results.querySelector('[data-video-vkey]') == null,
      redirectedToSearch: false,
      relatedTags: relatedTags,
      supportedSearchCategoryIds: supportedSearchCategoryIds,
    );
  }

  static bool _inChrome(html_dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      final tag = node.localName;
      if (tag == 'header' || tag == 'nav' || tag == 'footer') return true;
      final marker = '${node.className} ${node.id}'.toLowerCase();
      if (marker.contains('dropdown') ||
          marker.contains('headersubmenu') ||
          marker.contains('filtermenu')) {
        return true;
      }
    }
    return false;
  }

  static List<String> _extractRelatedTags(
    html_dom.Document document, {
    String? currentCategory,
  }) {
    final seen = <String>{};
    final tags = <String>[];
    for (final link in document.querySelectorAll(
      '#relatedSearchTermsSlider a.gtm-event-related-searches, '
      '#relatedSearchTermsSlider a[data-label="search_pill"], '
      '.relatedSearch a[href*="/video/search?search="], '
      '.relatedSearchTermsRow a[data-ga], '
      '#relatedSearches a[href*="/video/search?search="], '
      '.relatedSearches a[href*="/video/search?search="], '
      '.relatedSearchTerms a[href*="/video/search?search="]',
    )) {
      if (_inChrome(link)) continue;
      final href = link.attributes['href'] ?? '';
      final uri = Uri.tryParse(href);
      if (uri != null && uri.queryParameters.containsKey('o')) continue;
      final raw = decodeHtmlText(
        firstText([link.attributes['data-ga'], link.text]),
      ).trim();
      if (raw.isEmpty || raw.length > 60) continue;
      if (seen.add(raw.toLowerCase())) {
        tags.add(raw);
        if (tags.length >= 16) break;
      }
    }
    if (tags.isNotEmpty) return List<String>.unmodifiable(tags);

    // Category browse pages expose official companion refinements via
    // `/video/incategories/<slug1>/<slug2>` pills.
    final excluded = <String>{};
    final rawCurrent = currentCategory?.trim().toLowerCase() ?? '';
    if (rawCurrent.isNotEmpty) {
      excluded.add(rawCurrent);
      final stripped = rawCurrent.replaceFirst(
        _trailingNumericDisambiguator,
        '',
      );
      excluded.add(stripped);
      excluded.add(stripped.replaceAll('-', ' ').trim());
      for (final suffix in const ['lesbian', 'gay']) {
        if (stripped.endsWith('-$suffix') &&
            stripped.length > suffix.length + 1) {
          final base = stripped.substring(
            0,
            stripped.length - suffix.length - 1,
          );
          excluded.addAll([suffix, base, base.replaceAll('-', ' ').trim()]);
        }
      }
      if (stripped == '180') excluded.add('vr 180');
      if (stripped == '360') excluded.add('vr 360');
      if (rawCurrent == 'hd' || rawCurrent == 'hd-porn') {
        excluded.addAll(const ['hd', 'hd-porn', 'hd porn']);
      }
    }
    for (final link in document.querySelectorAll(
      'a[href^="/video/incategories/"]',
    )) {
      if (_inChrome(link)) continue;
      final href = link.attributes['href'] ?? '';
      final uri = Uri.tryParse(href);
      if (uri == null ||
          uri.pathSegments.length < 4 ||
          uri.queryParameters.containsKey('o')) {
        continue;
      }
      final slugs = uri.pathSegments
          .skip(2)
          .map((segment) => Uri.decodeComponent(segment).trim().toLowerCase())
          .where((segment) => segment.isNotEmpty)
          .toList(growable: false);
      if (slugs.length < 2) continue;
      for (final slug in slugs) {
        if (slug == '18-25' || excluded.contains(slug)) continue;
        final cleanedSlug = slug.replaceFirst(
          _trailingNumericDisambiguator,
          '',
        );
        if (excluded.contains(cleanedSlug)) continue;
        final String tag;
        if (cleanedSlug == '180') {
          tag = 'vr 180';
        } else if (cleanedSlug == '360') {
          tag = 'vr 360';
        } else if (_digitsOnlySlug.hasMatch(cleanedSlug)) {
          continue;
        } else {
          tag = cleanedSlug.replaceAll('-', ' ').trim();
        }
        if (tag.isEmpty || tag.length > 40 || excluded.contains(tag)) continue;
        if (seen.add(tag)) {
          tags.add(tag);
          if (tags.length >= 12) return List<String>.unmodifiable(tags);
        }
      }
    }
    return List<String>.unmodifiable(tags);
  }

  static Set<int> _extractSupportedSearchCategoryIds(
    html_dom.Document document,
  ) {
    final ids = <int>{};
    for (final input in document.querySelectorAll(
      'input[id^="includedCats_"]',
    )) {
      final match = _includedCategoryIdPattern.firstMatch(input.id);
      final id = positiveInt(match?.group(1));
      if (id != null) ids.add(id);
    }
    return ids;
  }
}
