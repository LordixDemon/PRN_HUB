// ignore_for_file: avoid_print
// Live smoke test against the real site. NOT part of the normal `flutter test`
// run (lives outside `test/`). Run explicitly:
//
//   flutter test test_live/site_routes_test.dart
//
// Optional: LIVE_DUMP_DIR=<dir> to choose where failing raw pages are saved.
//
// Polite by design: requests are serialized with a small gap. Catalog pages no
// longer issue per-card `/webmasters/video_by_id` requests (only explicit
// `refreshSummary` and metadata-less `fetchRelated` call it), and any
// unexpected `/webmasters/video_by_id` traffic is capped to a small budget.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:prn_hub/src/core/site_profile.dart';
import 'package:prn_hub/src/data/catalog_filters.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player_utils.dart';

// Inside the git-ignored build folder of the project.
const _defaultDumpDir = 'build/live-dumps';

final _dumpDir = Platform.environment['LIVE_DUMP_DIR'] ?? _defaultDumpDir;

class _Captured {
  _Captured(this.method, this.url, this.status, this.contentType, this.body);
  final String method;
  final Uri url;
  final int status;
  final String contentType;
  final List<int> body;
}

/// Wraps the real client: serializes requests, captures bodies for dumping,
/// and caps real metadata lookups.
class _PoliteClient extends http.BaseClient {
  _PoliteClient(this._inner);

  final http.Client _inner;
  final captured = <_Captured>[];
  int realRequests = 0;
  int stubbedMetadata = 0;
  int metadataBudget = 8;
  bool allowAllMetadata = false;
  Future<void> _gate = Future.value();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final isMetadata = request.url.path == '/webmasters/video_by_id';
    if (isMetadata && !allowAllMetadata) {
      if (metadataBudget <= 0) {
        stubbedMetadata++;
        return http.StreamedResponse(
          Stream.value(utf8.encode('{}')),
          404,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      metadataBudget--;
    }
    final previous = _gate;
    final done = Completer<void>();
    _gate = done.future;
    await previous;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      realRequests++;
      final response = await _inner.send(request);
      final bytes = await response.stream.toBytes();
      captured.add(
        _Captured(
          request.method,
          request.url,
          response.statusCode,
          response.headers['content-type'] ?? '',
          bytes,
        ),
      );
      if (captured.length > 30) captured.removeAt(0);
      return http.StreamedResponse(
        Stream.value(bytes),
        response.statusCode,
        contentLength: bytes.length,
        request: request,
        headers: response.headers,
        reasonPhrase: response.reasonPhrase,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
      );
    } finally {
      done.complete();
    }
  }

  @override
  void close() => _inner.close();
}

class _Row {
  _Row(this.name);
  final String name;
  String result = 'OK';
  String statuses = '';
  String counts = '';
  final notes = <String>[];
  String get line =>
      '| $name | $result | $statuses | $counts | ${notes.join('; ')} |';
}

final _rows = <_Row>[];
final _log = <String>[];
late _PoliteClient _polite;
late PornhubClient _client;
final _media = http.Client();
var _mediaRequests = 0;

final _durationPattern = RegExp(r'^\d{1,3}:\d{2}(:\d{2})?$');

String _fileSafe(String value) =>
    value.replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_');

Future<T?> _check<T>(
  String name,
  Future<T> Function() body, {
  void Function(_Row row, T value)? inspect,
}) async {
  final row = _Row(name);
  _rows.add(row);
  final logStart = _log.length;
  final captureStart = _polite.captured.length;
  T? value;
  try {
    value = await body();
    inspect?.call(row, value as T);
  } catch (error, stack) {
    row.result = 'FAIL';
    final status = error is PornhubClientException ? error.statusCode : null;
    row.notes.add(
      'error=${error.runtimeType}'
      '${status == null ? '' : ' status=$status'}: '
      '${error.toString().split('\n').first}',
    );
    print('FAIL $name: $error\n$stack');
  }
  // Page statuses only; optional `/webmasters/video_by_id` lookups are
  // summarized separately.
  final metadataIds = <String>{};
  final statuses = <String>[];
  var metadataResponses = 0;
  for (final line in _log.skip(logStart)) {
    final start = RegExp(
      r'HTTP #(\d+) start .*target=\S*video_by_id',
    ).firstMatch(line);
    if (start != null) {
      metadataIds.add(start.group(1)!);
      continue;
    }
    final response = RegExp(
      r'HTTP #(\d+) response attempt=\d+ status=(\d+)',
    ).firstMatch(line);
    if (response == null) continue;
    if (metadataIds.contains(response.group(1))) {
      metadataResponses++;
    } else {
      statuses.add(response.group(2)!);
    }
  }
  row.statuses =
      '${statuses.isEmpty ? 'cache/none' : statuses.join(',')}'
      '${metadataResponses == 0 ? '' : ' (+$metadataResponses meta)'}';
  if (row.result != 'OK') {
    final start = captureStart.clamp(0, _polite.captured.length);
    final relevant = _polite.captured
        .sublist(start)
        .where((c) => c.url.path != '/webmasters/video_by_id')
        .toList();
    Directory(_dumpDir).createSync(recursive: true);
    for (var i = 0; i < relevant.length; i++) {
      final c = relevant[i];
      final ext = c.contentType.contains('json') ? 'json' : 'html';
      final file = File('$_dumpDir/${_fileSafe(name)}_$i.$ext');
      file.writeAsBytesSync(c.body);
      row.notes.add('saved ${file.path} (${c.status} ${c.url.path})');
    }
  }
  print(row.line);
  return value;
}

void _inspectVideos(
  _Row row,
  List<VideoSummary> videos, {
  List<VideoSummary>? previousPage,
  bool expectCreator = false,
  bool expectNonEmpty = true,
  bool allowZeroViews = false,
}) {
  final ids = videos.map((v) => v.id).toList();
  final unique = ids.toSet();
  final noTitle = videos.where((v) => v.title.trim().isEmpty).length;
  final noThumb = videos.where((v) => v.thumbnailUrl.isEmpty).length;
  final noDuration = videos.where((v) => v.duration.isEmpty).length;
  final badDuration = videos
      .where(
        (v) => v.duration.isNotEmpty && !_durationPattern.hasMatch(v.duration),
      )
      .toList();
  final zeroViews = videos.where((v) => v.views <= 0).length;
  final noCreator = videos.where((v) => v.creator == null).length;
  final withPreview = videos.where((v) => v.previewUrl != null).length;
  final rated = videos.where((v) => v.rating > 0).length;
  row.counts =
      'n=${videos.length} dupIds=${ids.length - unique.length} '
      'noTitle=$noTitle noThumb=$noThumb noDur=$noDuration '
      'badDur=${badDuration.length} views0=$zeroViews '
      'noCreator=$noCreator preview=$withPreview rated=$rated';
  if (videos.isEmpty) {
    if (expectNonEmpty) row.result = 'EMPTY';
    return;
  }
  if (ids.length != unique.length) row.notes.add('duplicate ids');
  if (noTitle > 0 || noThumb > 0) row.notes.add('missing title/thumb');
  if (noDuration > videos.length / 2) row.notes.add('most durations empty');
  if (badDuration.isNotEmpty) {
    row.notes.add(
      'odd durations e.g. "${badDuration.take(3).map((v) => v.duration).join('","')}"',
    );
  }
  if (!allowZeroViews && zeroViews > videos.length / 2) {
    row.notes.add('most views==0');
  }
  if (expectCreator && noCreator > videos.length / 2) {
    row.notes.add('most creators missing');
  }
  if (previousPage != null) {
    final overlap = previousPage.map((v) => v.id).toSet().intersection(unique);
    row.notes.add('overlap_with_p1=${overlap.length}');
    if (overlap.length == unique.length) {
      row.result = 'WARN';
      row.notes.add('page 2 identical to page 1');
    }
  }
  if (row.notes.any(
    (n) =>
        n.startsWith('most ') ||
        n.startsWith('missing') ||
        n.startsWith('duplicate'),
  )) {
    if (row.result == 'OK') row.result = 'WARN';
  }
}

Future<void> _mediaGet(
  String label,
  String url, {
  required Map<String, String> headers,
  required bool Function(int status, String contentType, List<int> body) ok,
  bool ranged = false,
  void Function(List<int> body)? onBody,
}) async {
  final row = _Row('MEDIA $label');
  _rows.add(row);
  try {
    final uri = Uri.parse(url);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    _mediaRequests++;
    final response = await _media
        .get(uri, headers: {...headers, if (ranged) 'Range': 'bytes=0-2047'})
        .timeout(const Duration(seconds: 25));
    final type = response.headers['content-type'] ?? '-';
    row.statuses = '${response.statusCode}';
    row.counts =
        'host=${uri.host} type=$type bytes=${response.bodyBytes.length}';
    if (!ok(response.statusCode, type, response.bodyBytes)) {
      row.result = 'FAIL';
      Directory(_dumpDir).createSync(recursive: true);
      final file = File('$_dumpDir/${_fileSafe(row.name)}.bin');
      final body = response.bodyBytes;
      file.writeAsBytesSync(
        body.length > 65536 ? body.sublist(0, 65536) : body,
      );
      row.notes.add('saved ${file.path}');
    } else {
      onBody?.call(response.bodyBytes);
    }
  } catch (error) {
    row.result = 'FAIL';
    row.notes.add(
      'error=${error.runtimeType}: ${error.toString().split('\n').first.replaceAll(RegExp(r'https?://\S+'), '<url>')}',
    );
  }
  print(row.line);
}

bool _isImage(int status, String type, List<int> _) =>
    status == 200 && type.startsWith('image/');

Future<void> _thumb(String label, String url) => _mediaGet(
  'thumb $label',
  url,
  headers: SiteProfile.imageHeaders,
  ok: _isImage,
);

Future<void> _preview(String label, String url) => _mediaGet(
  'preview $label',
  url,
  headers: SiteProfile.imageHeaders,
  ranged: true,
  ok: (status, type, _) =>
      (status == 200 || status == 206) &&
      (type.startsWith('video/') ||
          type.contains('octet-stream') ||
          type.startsWith('image/')),
);

String? _firstUri(String playlist) {
  for (final line in const LineSplitter().convert(playlist)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (!trimmed.startsWith('#')) return trimmed;
  }
  return null;
}

Future<void> _hls(String label, VideoDetails details) async {
  if (details.streams.isEmpty) {
    final row = _Row('MEDIA hls $label')
      ..result = 'FAIL'
      ..notes.add('no streams');
    _rows.add(row);
    print(row.line);
    return;
  }
  final stream = selectDefaultVideoStream(details.streams);
  final headers = _client.playerHeaders(details.summary.pageUrl);
  String? masterBody;
  await _mediaGet(
    'hls-master $label (${stream.quality})',
    stream.url,
    headers: headers,
    ok: (status, _, body) =>
        status == 200 &&
        utf8
            .decode(body, allowMalformed: true)
            .trimLeft()
            .startsWith('#EXTM3U'),
    onBody: (body) => masterBody = utf8.decode(body, allowMalformed: true),
  );
  if (masterBody == null) return;
  final masterUri = Uri.parse(stream.url);
  final isMaster = masterBody!.contains('#EXT-X-STREAM-INF');
  String? mediaBody;
  Uri mediaUri = masterUri;
  if (isMaster) {
    final variant = _firstUri(masterBody!);
    if (variant == null) {
      final row = _Row('MEDIA hls-variant $label')
        ..result = 'FAIL'
        ..notes.add('master has no variant uri');
      _rows.add(row);
      print(row.line);
      return;
    }
    mediaUri = masterUri.resolve(variant);
    await _mediaGet(
      'hls-variant $label',
      mediaUri.toString(),
      headers: headers,
      ok: (status, _, body) =>
          status == 200 &&
          utf8
              .decode(body, allowMalformed: true)
              .trimLeft()
              .startsWith('#EXTM3U'),
      onBody: (body) => mediaBody = utf8.decode(body, allowMalformed: true),
    );
  } else {
    mediaBody = masterBody;
  }
  if (mediaBody == null) return;
  final segment = _firstUri(mediaBody!);
  if (segment == null) {
    final row = _Row('MEDIA hls-segment $label')
      ..result = 'FAIL'
      ..notes.add('media playlist has no segment uri');
    _rows.add(row);
    print(row.line);
    return;
  }
  await _mediaGet(
    'hls-segment $label',
    mediaUri.resolve(segment).toString(),
    headers: headers,
    ranged: true,
    ok: (status, _, body) =>
        (status == 200 || status == 206) && body.isNotEmpty,
  );
}

void main() {
  test('live site routes', () async {
    _polite = _PoliteClient(http.Client());
    _client = PornhubClient(
      httpClient: _polite,
      networkLog: (message) {
        _log.add(message);
        if (!message.contains('metadata_failure')) print('  log: $message');
      },
    );
    addTearDown(() {
      _client.close();
      _media.close();
    });

    // --- Categories first: category routes resolve ids through this map.
    final categories =
        await _check<List<String>>(
          'fetchCategories',
          _client.fetchCategories,
          inspect: (row, value) {
            row.counts = 'n=${value.length}';
            if (value.isEmpty) row.result = 'EMPTY';
          },
        ) ??
        const <String>[];
    final category = categories.firstWhere(
      (c) => c.toLowerCase() == 'amateur',
      orElse: () => categories.isEmpty ? '' : categories.first,
    );
    print('category under test: index ${categories.indexOf(category)}');

    // --- fetchVideos for every order, pages 1 and 2.
    final firstPages = <CatalogOrder, List<VideoSummary>>{};
    for (final order in CatalogOrder.values) {
      final p1 = await _check<List<VideoSummary>>(
        'fetchVideos order=${order.name} p1',
        () => _client.fetchVideos(order: order),
        inspect: (row, v) => _inspectVideos(
          row,
          v,
          expectCreator: true,
          allowZeroViews: order == CatalogOrder.newest,
        ),
      );
      firstPages[order] = p1 ?? const [];
      await _check<List<VideoSummary>>(
        'fetchVideos order=${order.name} p2',
        () => _client.fetchVideos(order: order, page: 2),
        inspect: (row, v) => _inspectVideos(
          row,
          v,
          previousPage: p1,
          expectCreator: true,
          allowZeroViews: order == CatalogOrder.newest,
        ),
      );
    }

    // --- Category, query, query+category.
    List<VideoSummary>? categoryP1;
    if (category.isNotEmpty) {
      categoryP1 = await _check<List<VideoSummary>>(
        'fetchVideos category p1',
        () => _client.fetchVideos(category: category),
        inspect: (row, v) => _inspectVideos(row, v),
      );
      await _check<List<VideoSummary>>(
        'fetchVideos category p2 (order=newest)',
        () => _client.fetchVideos(
          category: category,
          page: 2,
          order: CatalogOrder.newest,
        ),
        inspect: (row, v) => _inspectVideos(row, v, previousPage: categoryP1),
      );
    }
    const query = 'amateur';
    final queryP1 = await _check<List<VideoSummary>>(
      'fetchVideos query p1',
      () => _client.fetchVideos(query: query),
      inspect: (row, v) => _inspectVideos(row, v),
    );
    await _check<List<VideoSummary>>(
      'fetchVideos query p2',
      () => _client.fetchVideos(query: query, page: 2),
      inspect: (row, v) => _inspectVideos(row, v, previousPage: queryP1),
    );
    if (category.isNotEmpty) {
      await _check<List<VideoSummary>>(
        'fetchVideos query+category p1',
        () => _client.fetchVideos(query: 'hd', category: category),
        inspect: (row, v) => _inspectVideos(row, v),
      );
    }
    // Webmasters API fallback (category outside the official directory).
    await _check<List<VideoSummary>>(
      'fetchVideos webmasters fallback (unknown category)',
      () => _client.fetchVideos(category: 'zz-unknown-category'),
      inspect: (row, v) => _inspectVideos(row, v, expectNonEmpty: false),
    );

    // --- Tags.
    final tags =
        await _check<List<String>>(
          'fetchTags prefix=a',
          () => _client.fetchTags(prefix: 'a'),
          inspect: (row, value) {
            row.counts = 'n=${value.length}';
            if (value.isEmpty) row.result = 'EMPTY';
          },
        ) ??
        const <String>[];
    // Prefer a common-looking short tag so results are likely non-empty.
    final tag = tags.contains('amateur')
        ? 'amateur'
        : (tags.isEmpty ? 'amateur' : tags[tags.length ~/ 2]);
    final taggedP1 = await _check<List<VideoSummary>>(
      'fetchTaggedVideos p1 (order=mostViewed)',
      () => _client.fetchTaggedVideos(
        tags: [tag],
        order: CatalogOrder.mostViewed,
      ),
      inspect: (row, v) => _inspectVideos(row, v),
    );
    await _check<List<VideoSummary>>(
      'fetchTaggedVideos p2 (order=mostViewed)',
      () => _client.fetchTaggedVideos(
        tags: [tag],
        order: CatalogOrder.mostViewed,
        page: 2,
      ),
      inspect: (row, v) => _inspectVideos(row, v, previousPage: taggedP1),
    );
    if (category.isNotEmpty) {
      await _check<List<VideoSummary>>(
        'fetchFilteredVideos category+tag (order=topRated)',
        () => _client.fetchFilteredVideos(
          filters: CatalogFilters(
            category: category,
            tags: [tag],
            order: CatalogOrder.topRated,
          ),
        ),
        inspect: (row, v) => _inspectVideos(row, v),
      );
      await _check<List<VideoSummary>>(
        'fetchFilteredVideos category only (order=mostViewed)',
        () => _client.fetchFilteredVideos(
          filters: CatalogFilters(
            category: category,
            order: CatalogOrder.mostViewed,
          ),
        ),
        inspect: (row, v) => _inspectVideos(row, v),
      );
    }

    // --- Video details.
    final pool = <VideoSummary>[
      ...?firstPages[CatalogOrder.featured],
      ...?firstPages[CatalogOrder.newest],
    ];
    final detailsList = <VideoDetails>[];
    for (final summary in pool.take(3)) {
      final index = detailsList.length + 1;
      final details = await _check<VideoDetails>(
        'fetchVideoDetails #$index (${summary.id})',
        () => _client.fetchVideoDetails(summary),
        inspect: (row, d) {
          row.counts =
              'streams=${d.streams.map((s) => '${s.quality}/${s.format}').join(',')} '
              'poster=${d.posterUrl.isNotEmpty} creator=${d.creator?.canOpen ?? false} '
              'desc=${d.description.isNotEmpty} dur=${d.summary.duration}';
          if (d.streams.isEmpty) row.result = 'FAIL';
          if (d.posterUrl.isEmpty || d.creator == null) {
            if (row.result == 'OK') row.result = 'WARN';
          }
        },
      );
      if (details != null) detailsList.add(details);
    }

    // --- refreshSummary + fetchRelated (needs real metadata).
    VideoSummary? refreshed;
    if (pool.isNotEmpty) {
      _polite.allowAllMetadata = true;
      refreshed = await _check<VideoSummary>(
        'refreshSummary (${pool.first.id})',
        () => _client.refreshSummary(pool.first.id),
        inspect: (row, s) {
          row.counts =
              'title=${s.title.isNotEmpty} dur=${s.duration} views=${s.views} '
              'rating=${s.rating} votes=${s.ratingCount} date=${s.publishDate.isNotEmpty} '
              'tags=${s.tags.length} cats=${s.categories.length} thumb=${s.thumbnailUrl.isNotEmpty}';
          if (s.id.isEmpty || s.title.isEmpty) row.result = 'FAIL';
        },
      );
      _polite.allowAllMetadata = false;
      await _check<List<VideoSummary>>(
        'fetchRelated',
        () => _client.fetchRelated(refreshed ?? pool.first),
        inspect: (row, v) => _inspectVideos(row, v),
      );
    }

    // --- Shorts.
    final shortsP1 = await _check<List<VideoSummary>>(
      'fetchShorts p1',
      () => _client.fetchShorts(),
      inspect: (row, v) => _inspectVideos(row, v, allowZeroViews: true),
    );
    final shortsP2 = await _check<List<VideoSummary>>(
      'fetchShorts p2',
      () => _client.fetchShorts(page: 2),
      inspect: (row, v) =>
          _inspectVideos(row, v, previousPage: shortsP1, allowZeroViews: true),
    );
    VideoDetails? shortDetails;
    if (shortsP1 != null && shortsP1.isNotEmpty) {
      final short = shortsP1.first;
      shortDetails = await _check<VideoDetails>(
        'fetchShortDetails (${short.id})',
        () => _client.fetchShortDetails(short),
        inspect: (row, d) {
          row.counts =
              'streams=${d.streams.map((s) => '${s.quality}/${s.format}').join(',')} '
              'poster=${d.posterUrl.isNotEmpty} creator=${d.creator?.canOpen ?? false}';
          if (d.streams.isEmpty) row.result = 'FAIL';
          if (_log.any((l) => l.contains('short_details_fallback'))) {
            row.notes.add('used view_video.php fallback');
          }
        },
      );
    }

    // --- Creator.
    final creatorCandidates = <CreatorSummary>[
      for (final d in detailsList)
        if (d.creator != null && d.creator!.canOpen) d.creator!,
      for (final v in pool)
        if (v.creator != null && v.creator!.canOpen) v.creator!,
    ];
    // Prefer models: they usually have photo albums and shorts.
    creatorCandidates.sort(
      (a, b) =>
          (a.kind == 'model' ? 0 : 1).compareTo(b.kind == 'model' ? 0 : 1),
    );
    print(
      'creator candidates kinds: '
      '${creatorCandidates.map((c) => c.kind.isEmpty ? '?' : c.kind).join(',')}',
    );
    CreatorProfile? profile;
    var creatorAttempts = 0;
    for (final candidate in creatorCandidates) {
      if (creatorAttempts >= 2) break;
      creatorAttempts++;
      profile = await _check<CreatorProfile>(
        'fetchCreatorProfile #$creatorAttempts (kind=${candidate.kind})',
        () => _client.fetchCreatorProfile(candidate),
        inspect: (row, p) {
          row.counts =
              'name=${p.creator.name.isNotEmpty} avatar=${p.avatarUrl.isNotEmpty} '
              'cover=${p.coverUrl.isNotEmpty} desc=${p.description.isNotEmpty} '
              'videosUrl=${Uri.tryParse(p.videosUrl)?.path} '
              'photosUrl=${p.photosUrl == null ? '-' : Uri.tryParse(p.photosUrl!)?.path} '
              'shortsUrl=${p.shortsUrl == null ? '-' : Uri.tryParse(p.shortsUrl!)?.path} '
              'counts v/p/s=${p.videoCount}/${p.photoCount}/${p.shortsCount}';
          if (p.avatarUrl.isEmpty) row.result = 'WARN';
        },
      );
      if (profile != null && profile.photosUrl != null) break;
    }
    List<VideoSummary>? creatorVideos;
    List<PhotoAlbumSummary>? albums;
    List<PhotoItem>? photos;
    PhotoItem? photoDetails;
    if (profile != null) {
      final p = profile;
      creatorVideos = await _check<List<VideoSummary>>(
        'fetchCreatorVideos p1',
        () => _client.fetchCreatorVideos(p),
        inspect: (row, v) => _inspectVideos(row, v, expectCreator: true),
      );
      await _check<List<VideoSummary>>(
        'fetchCreatorShorts p1',
        () => _client.fetchCreatorShorts(p),
        inspect: (row, v) {
          _inspectVideos(row, v, expectNonEmpty: p.shortsUrl != null);
          if (p.shortsUrl == null) row.notes.add('profile has no shortsUrl');
        },
      );
      albums = await _check<List<PhotoAlbumSummary>>(
        'fetchCreatorPhotoAlbums p1',
        () => _client.fetchCreatorPhotoAlbums(p),
        inspect: (row, a) {
          final ids = a.map((x) => x.id).toList();
          row.counts =
              'n=${a.length} dupIds=${ids.length - ids.toSet().length} '
              'noTitle=${a.where((x) => x.title.isEmpty).length} '
              'noCover=${a.where((x) => x.coverUrl.isEmpty).length} '
              'count0=${a.where((x) => x.photoCount <= 0).length}';
          if (a.isEmpty && p.photosUrl != null && p.photoCount > 0) {
            row.result = 'EMPTY';
          }
          if (a.isEmpty && p.photosUrl != null && p.photoCount == 0) {
            row.notes.add('creator has no photo albums');
          }
          if (p.photosUrl == null) row.notes.add('profile has no photosUrl');
        },
      );
      if (albums != null && albums.isNotEmpty) {
        final album = albums.first;
        photos = await _check<List<PhotoItem>>(
          'fetchAlbumPhotos (${album.id})',
          () => _client.fetchAlbumPhotos(album),
          inspect: (row, ph) {
            final ids = ph.map((x) => x.id).toList();
            row.counts =
                'n=${ph.length} dupIds=${ids.length - ids.toSet().length} '
                'noImage=${ph.where((x) => x.imageUrl.isEmpty).length} '
                'noThumb=${ph.where((x) => x.thumbnailUrl.isEmpty).length} '
                'noPage=${ph.where((x) => x.pageUrl.isEmpty).length}';
            if (ph.isEmpty) row.result = 'EMPTY';
          },
        );
        if (photos != null && photos.isNotEmpty) {
          final photo = photos.first;
          photoDetails = await _check<PhotoItem>(
            'fetchPhotoDetails (${photo.id})',
            () => _client.fetchPhotoDetails(photo),
            inspect: (row, d) {
              row.counts =
                  'imageUrl=${d.imageUrl.isNotEmpty} '
                  'upgraded=${d.imageUrl != photo.imageUrl} '
                  'host=${Uri.tryParse(d.imageUrl)?.host}';
              if (d.imageUrl.isEmpty) row.result = 'FAIL';
            },
          );
        }
      }
    }

    // --- Media links.
    String? firstThumb(List<VideoSummary>? v) =>
        v == null || v.isEmpty ? null : v.first.thumbnailUrl;
    final thumbs = <String, String?>{
      'homepage': firstThumb(firstPages[CatalogOrder.featured]),
      'browse-newest': firstThumb(firstPages[CatalogOrder.newest]),
      'search': firstThumb(queryP1),
      'shorts': firstThumb(shortsP1 ?? shortsP2),
      'creator-videos': firstThumb(creatorVideos),
    };
    for (final entry in thumbs.entries) {
      if (entry.value != null && entry.value!.isNotEmpty) {
        await _thumb(entry.key, entry.value!);
      }
    }
    final previewSource = [
      ...?firstPages[CatalogOrder.featured],
      ...?firstPages[CatalogOrder.newest],
      ...?shortsP1,
    ].where((v) => v.previewUrl != null).take(2).toList();
    for (final v in previewSource) {
      await _preview(v.id, v.previewUrl!);
    }
    if (albums != null &&
        albums.isNotEmpty &&
        albums.first.coverUrl.isNotEmpty) {
      await _thumb('album-cover', albums.first.coverUrl);
    }
    if (profile != null && profile.avatarUrl.isNotEmpty) {
      await _thumb('creator-avatar', profile.avatarUrl);
    }
    for (final d in detailsList.take(2)) {
      await _hls('video ${d.summary.id}', d);
    }
    if (shortDetails != null) {
      await _hls('short ${shortDetails.summary.id}', shortDetails);
    }
    if (photoDetails != null && photoDetails.imageUrl.isNotEmpty) {
      await _thumb('photo-full', photoDetails.imageUrl);
    }

    // --- Summary.
    print('\n==== LIVE SUMMARY ====');
    print(
      'site requests (real)=${_polite.realRequests} '
      'metadata stubbed locally=${_polite.stubbedMetadata} '
      'media requests=$_mediaRequests',
    );
    print('| check | result | http | counts | notes |');
    print('|---|---|---|---|---|');
    for (final row in _rows) {
      print(row.line);
    }
    Directory(_dumpDir).createSync(recursive: true);
    File('$_dumpDir/summary.md').writeAsStringSync(
      [
        'site requests (real)=${_polite.realRequests} '
            'metadata stubbed=${_polite.stubbedMetadata} media=$_mediaRequests',
        '| check | result | http | counts | notes |',
        '|---|---|---|---|---|',
        ..._rows.map((r) => r.line),
      ].join('\n'),
    );
    final failed = _rows.where(
      (r) => r.result == 'FAIL' || r.result == 'EMPTY',
    );
    expect(
      failed.map((r) => r.name).toList(),
      isEmpty,
      reason: 'live routes failing',
    );
  }, timeout: const Timeout(Duration(minutes: 20)));
}
