import 'dart:io';

import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

Future<void> main() async {
  final client = PornhubClient();
  try {
    final categories = await client.fetchCategories();
    final featured = await client.fetchVideos();
    final featuredPage2 = await client.fetchVideos(page: 2);
    final newest = await client.fetchVideos(order: CatalogOrder.newest);
    final best = await client.fetchVideos(order: CatalogOrder.topRated);
    final segmentedCategory = await client.fetchVideos(
      category: 'fisting-lesbian',
    );
    final segmentedCategoryPage2 = await client.fetchVideos(
      page: 2,
      category: 'fisting-lesbian',
    );
    final search = await client.fetchVideos(query: 'fitness');
    if (featured.isEmpty ||
        featuredPage2.isEmpty ||
        newest.isEmpty ||
        best.isEmpty ||
        search.isEmpty) {
      throw StateError('A live catalog feed returned no videos.');
    }
    if (segmentedCategory.length < 20 || segmentedCategoryPage2.length < 20) {
      throw StateError('Segmented category pagination is unexpectedly short.');
    }
    final featuredIds = featured.map((video) => video.id).toSet();
    final featuredPage2Ids = featuredPage2.map((video) => video.id).toSet();
    final newestIds = newest.map((video) => video.id).toSet();
    if (featuredIds.containsAll(newestIds) &&
        newestIds.containsAll(featuredIds)) {
      throw StateError('Featured and newest feeds are identical.');
    }
    if (featuredPage2Ids.difference(featuredIds).isEmpty) {
      throw StateError('Featured page 2 contains no new videos.');
    }
    final categoryIds = segmentedCategory.map((video) => video.id).toSet();
    final categoryPage2Ids = segmentedCategoryPage2
        .map((video) => video.id)
        .toSet();
    if (categoryPage2Ids.difference(categoryIds).isEmpty) {
      throw StateError('Segmented category page 2 contains no new videos.');
    }
    for (var index = 1; index < best.length; index++) {
      if (best[index].rating > best[index - 1].rating) {
        throw StateError('Best feed is not sorted by rating.');
      }
    }
    final refreshed = await client.refreshSummary(featured.first.id);
    if (refreshed.rating <= 0 || refreshed.ratingCount <= 0) {
      throw StateError(
        'Live rating metadata is invalid for ${featured.first.id}.',
      );
    }
    final sampledQualities = <String>[];
    for (final video in featured.take(6)) {
      final details = await client.fetchVideoDetails(video);
      final qualities = details.streams
          .map((stream) => stream.quality)
          .toList();
      if (qualities.contains('0p')) {
        throw StateError('Invalid 0p quality for ${video.id}.');
      }
      sampledQualities.add('${video.id}: ${qualities.join(', ')}');
    }
    stdout.writeln(
      'Live smoke test passed: ${categories.length} categories, '
      '${featured.length}+${featuredPage2.length} featured items, '
      '${newest.length} newest items, '
      '${best.length} monthly best items, '
      '${segmentedCategory.length}+${segmentedCategoryPage2.length} '
      'segmented category items, '
      '${search.length} official search items, '
      '${best.first.rating.toStringAsFixed(1)}% to '
      '${best.last.rating.toStringAsFixed(1)}% best range, '
      '${refreshed.rating.toStringAsFixed(1)}% rating '
      'from ${refreshed.ratingCount} votes.\n'
      'Quality samples:\n${sampledQualities.join('\n')}',
    );
  } finally {
    client.close();
  }
}
