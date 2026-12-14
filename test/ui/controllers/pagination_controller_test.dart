import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/controllers/paged_items_controller.dart';
import 'package:prn_hub/src/ui/controllers/paginated_video_controller.dart';

import '../../support/fake_client.dart';

void main() {
  group('PagedItemsController', () {
    test(
      'failed next page waits for explicit retry and keeps the page number',
      () async {
        final pages = <int>[];
        var fail = true;
        final controller = PagedItemsController<String>((page) async {
          pages.add(page);
          if (page == 2 && fail) throw StateError('offline');
          return ['page-$page'];
        }, idOf: (item) => item);
        addTearDown(controller.dispose);

        await controller.load();
        await controller.load(automatic: true);
        for (var i = 0; i < 5; i++) {
          await controller.load(automatic: true);
        }
        expect(pages, [1, 2]);
        expect(controller.items, ['page-1']);

        fail = false;
        await controller.load();
        expect(pages, [1, 2, 2]);
        expect(controller.items, ['page-1', 'page-2']);
        expect(controller.error, isNull);
      },
    );

    test('a repeated page ends pagination', () async {
      var calls = 0;
      final controller = PagedItemsController<String>((_) async {
        calls++;
        return ['same'];
      }, idOf: (item) => item);
      addTearDown(controller.dispose);

      await controller.load();
      await controller.load();
      await controller.load();
      expect(calls, 2);
      expect(controller.hasMore, isFalse);
    });

    test(
      'tolerates overlap when maxConsecutiveDuplicatePages is configured',
      () async {
        final controller = PagedItemsController<String>(
          (page) async => switch (page) {
            1 => ['a', 'b'],
            2 => ['a', 'b'],
            3 => ['c'],
            _ => [],
          },
          idOf: (item) => item,
          maxConsecutiveDuplicatePages: 2,
        );
        addTearDown(controller.dispose);

        await controller.load();
        await controller.load();
        expect(controller.hasMore, isTrue);
        await controller.load();
        expect(controller.items, ['a', 'b', 'c']);
      },
    );

    test(
      'new query clears previous results immediately and an error stays visible',
      () async {
        final pending = Completer<List<String>>();
        var calls = 0;
        final controller = PagedItemsController<String>(
          (_) => calls++ == 0 ? Future.value(['old']) : pending.future,
          idOf: (item) => item,
        );
        addTearDown(controller.dispose);

        await controller.load();
        final reset = controller.load(reset: true);
        expect(controller.items, isEmpty);
        pending.completeError(StateError('new query offline'));
        await reset;
        expect(controller.items, isEmpty);
        expect(controller.error, isNotNull);
      },
    );

    test('clear cancels stale results and allows the next query', () async {
      final pending = Completer<List<String>>();
      var calls = 0;
      final controller = PagedItemsController<String>(
        (_) => calls++ == 0 ? pending.future : Future.value(['new']),
        idOf: (item) => item,
      );
      addTearDown(controller.dispose);

      final old = controller.load();
      controller.clear();
      await controller.load();
      pending.complete(['stale']);
      await old;
      expect(controller.items, ['new']);
      expect(controller.loading, isFalse);
    });

    test('disposed pagination ignores pending results', () async {
      final pending = Completer<List<String>>();
      final controller = PagedItemsController<String>(
        (_) => pending.future,
        idOf: (item) => item,
      );
      final load = controller.load();
      controller.dispose();
      pending.complete(['stale']);
      await load;
      expect(controller.items, isEmpty);
    });

    test(
      'generic pagination uses the supplied identity and stops on empty page',
      () async {
        final requestedPages = <int>[];
        final controller = PagedItemsController<_FixtureItem>((page) async {
          requestedPages.add(page);
          return switch (page) {
            1 => const [_FixtureItem('a'), _FixtureItem('b')],
            2 => const [_FixtureItem('b'), _FixtureItem('c')],
            _ => const [],
          };
        }, idOf: (item) => item.key);
        addTearDown(controller.dispose);

        await controller.load();
        await controller.load();
        await controller.load();
        await controller.load();

        expect(controller.items.map((item) => item.key), ['a', 'b', 'c']);
        expect(requestedPages, [1, 2, 3]);
        expect(controller.hasMore, isFalse);
        expect(controller.error, isNull);
      },
    );
  });

  group('PaginatedVideoController', () {
    test(
      'loads pages, removes duplicates, and stops after an empty page',
      () async {
        final requestedPages = <int>[];
        final controller = PaginatedVideoController((page) async {
          requestedPages.add(page);
          return page == 1
              ? [
                  createTestVideo(1, id: 'first'),
                  createTestVideo(1, id: 'first'),
                  createTestVideo(2, id: 'second'),
                ]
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
        second.complete([createTestVideo(2, id: 'new')]);
        await newRequest;
        first.complete([createTestVideo(1, id: 'old')]);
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
        return [createTestVideo(1, id: 'recovered')];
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
  });
}

class _FixtureItem {
  const _FixtureItem(this.key);

  final String key;
}
