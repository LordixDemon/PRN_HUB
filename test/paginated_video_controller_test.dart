import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/controllers/paginated_video_controller.dart';

void main() {
  test(
    'loads pages, removes duplicates, and stops after an empty page',
    () async {
      final requestedPages = <int>[];
      final controller = PaginatedVideoController((page) async {
        requestedPages.add(page);
        return page == 1
            ? [_video('first'), _video('first'), _video('second')]
            : const [];
      });
      addTearDown(controller.dispose);

      await controller.load(reset: true);
      expect(controller.videos.map((video) => video.id), ['first', 'second']);
      expect(controller.loading, isFalse);
      expect(controller.hasMore, isTrue);

      await controller.load();
      await controller.load();
      expect(requestedPages, [1, 2]);
      expect(controller.hasMore, isFalse);
    },
  );

  test(
    'keeps the newest reset result when requests finish out of order',
    () async {
      final first = Completer<List<VideoSummary>>();
      final second = Completer<List<VideoSummary>>();
      var calls = 0;
      final controller = PaginatedVideoController((_) {
        return calls++ == 0 ? first.future : second.future;
      });
      addTearDown(controller.dispose);

      final oldRequest = controller.load(reset: true);
      final newRequest = controller.load(reset: true);
      second.complete([_video('new')]);
      await newRequest;
      first.complete([_video('old')]);
      await oldRequest;

      expect(controller.videos.single.id, 'new');
      expect(controller.loading, isFalse);
    },
  );

  test('retains an error for retry and clears it after success', () async {
    final failure = StateError('network failed');
    var shouldFail = true;
    final controller = PaginatedVideoController((_) async {
      if (shouldFail) throw failure;
      return [_video('recovered')];
    });
    addTearDown(controller.dispose);

    await controller.load(reset: true);
    expect(controller.error, same(failure));
    expect(controller.loading, isFalse);

    shouldFail = false;
    await controller.load(reset: true);
    expect(controller.error, isNull);
    expect(controller.videos.single.id, 'recovered');
  });
}

VideoSummary _video(String id) {
  return VideoSummary(
    id: id,
    title: id,
    pageUrl: 'https://example.test/$id',
    thumbnailUrl: 'https://example.test/$id.jpg',
    duration: '1:00',
    views: 0,
    rating: 0,
    ratingCount: 0,
    publishDate: '',
    tags: const [],
    categories: const [],
    performers: const [],
  );
}
