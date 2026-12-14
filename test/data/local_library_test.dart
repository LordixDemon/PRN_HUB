import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Persistence & Corruption Recovery', () {
    test(
      'damaged history records do not prevent startup or discard valid entries',
      () async {
        SharedPreferences.setMockInitialValues({
          'favorites_v1': jsonEncode([null, createTestVideo(1).toStoredJson()]),
          'history_v1': jsonEncode([
            {'video': 'wrong type'},
            {
              'video': createTestVideo(1).toStoredJson(),
              'openedAt': '2026-10-01T12:00:00',
              'positionSeconds': -50,
            },
            {
              'video': createTestVideo(2).toStoredJson(),
              'openedAt': '2026-10-02T12:00:00',
              'positionSeconds': 35,
            },
          ]),
        });
        final library = await LocalLibrary.load();
        addTearDown(library.dispose);
        expect(library.favorites.single.id, 'tv-video-1');
        expect(library.history.map((entry) => entry.video.id), [
          'tv-video-2',
          'tv-video-1',
        ]);
        expect(library.positionFor('tv-video-1'), 0);
        expect(library.positionFor('tv-video-2'), 35);
      },
    );

    test(
      'invalid preference types and malformed JSON recover independently',
      () async {
        SharedPreferences.setMockInitialValues({
          'favorites_v1': 5,
          'history_v1': '{bad',
        });
        final library = await LocalLibrary.load();
        addTearDown(library.dispose);
        expect(library.favorites, isEmpty);
        expect(library.history, isEmpty);
        await library.recordOpened(createTestVideo(0));
        await library.toggleFavorite(createTestVideo(0));
        final restored = await LocalLibrary.load();
        addTearDown(restored.dispose);
        expect(restored.favorites.single.id, 'tv-video-0');
        expect(restored.history.single.video.id, 'tv-video-0');
      },
    );

    test('stored history is bounded at startup', () async {
      SharedPreferences.setMockInitialValues({
        'history_v1': jsonEncode(
          List.generate(
            300,
            (i) => {
              'video': createTestVideo(i).toStoredJson(),
              'openedAt': DateTime(
                2026,
                1,
                1,
              ).add(Duration(minutes: i)).toIso8601String(),
              'positionSeconds': i,
            },
          ),
        ),
      });
      final library = await LocalLibrary.load();
      addTearDown(library.dispose);
      expect(library.history, hasLength(250));
      expect(library.history.last.video.id, 'tv-video-50');
    });
  });

  group('Positions, Concurrency & Listenables', () {
    test(
      'position changes notify the library and persist without changing recency',
      () async {
        SharedPreferences.setMockInitialValues({});
        final library = await LocalLibrary.load();
        addTearDown(library.dispose);
        await library.recordOpened(createTestVideo(0));
        final openedAt = library.history.single.openedAt;
        var notifications = 0;
        library.addListener(() => notifications++);
        await library.savePosition('tv-video-0', 42);
        await library.savePosition('tv-video-0', 42);
        await library.savePosition('tv-video-0', -1);
        expect(notifications, 1);
        expect(library.history.single.openedAt, openedAt);
        final restored = await LocalLibrary.load();
        addTearDown(restored.dispose);
        expect(restored.positionFor('tv-video-0'), 42);
      },
    );

    test(
      'rapid writes followed by clear cannot restore deleted records',
      () async {
        SharedPreferences.setMockInitialValues({});
        final library = await LocalLibrary.load();
        addTearDown(library.dispose);
        await Future.wait([
          library.recordOpened(createTestVideo(0)),
          library.savePosition('tv-video-0', 50),
          library.clearHistory(),
          library.toggleFavorite(createTestVideo(0)),
          library.clearFavorites(),
        ]);
        final restored = await LocalLibrary.load();
        addTearDown(restored.dispose);
        expect(restored.history, isEmpty);
        expect(restored.favorites, isEmpty);
      },
    );

    test('favoritesListenable ignores periodic savePosition updates', () async {
      SharedPreferences.setMockInitialValues({});
      final library = await LocalLibrary.load();
      addTearDown(library.dispose);

      var favTicks = 0;
      var allTicks = 0;
      library.favoritesListenable.addListener(() => favTicks++);
      library.addListener(() => allTicks++);

      await library.recordOpened(createTestVideo(0));
      await library.savePosition('tv-video-0', 45);
      expect(favTicks, 0);
      expect(allTicks, 2);

      await library.toggleFavorite(createTestVideo(0));
      expect(favTicks, 1);
    });
  });

  group('Followed Creators & Search History', () {
    test(
      'persists followed creators, deduplicates trailing slashes, and isolates listenable',
      () async {
        SharedPreferences.setMockInitialValues({});
        final library = await LocalLibrary.load();
        addTearDown(library.dispose);

        var followTicks = 0;
        library.followedCreatorsListenable.addListener(() => followTicks++);

        await library.recordOpened(createTestVideo(0));
        await library.savePosition('tv-video-0', 25);
        expect(followTicks, 0);

        const creator = CreatorSummary(
          name: 'Sweetie Fox',
          pageUrl: 'https://rt.pornhub.com/model/sweetie-fox/',
          kind: 'model',
          verified: true,
        );
        await library.toggleFollowCreator(creator);
        expect(followTicks, 1);
        expect(
          library.isFollowingCreator(
            'https://rt.pornhub.com/model/sweetie-fox',
          ),
          isTrue,
        );
        expect(library.followedCreators.single.verified, isTrue);

        final restored = await LocalLibrary.load();
        addTearDown(restored.dispose);
        expect(
          restored.isFollowingCreator(
            'https://rt.pornhub.com/model/sweetie-fox',
          ),
          isTrue,
        );

        await restored.toggleFollowCreator(creator);
        expect(restored.followedCreators, isEmpty);
      },
    );

    test(
      'persists search history, moves duplicates to top, bounds to 20, and recovers corrupt storage',
      () async {
        SharedPreferences.setMockInitialValues({
          'followed_creators_v1': '{broken',
          'search_history_v1': 42,
        });
        final library = await LocalLibrary.load();
        addTearDown(library.dispose);
        expect(library.followedCreators, isEmpty);
        expect(library.searchHistory, isEmpty);

        var searchTicks = 0;
        library.searchHistoryListenable.addListener(() => searchTicks++);

        for (var i = 0; i < 25; i++) {
          await library.recordSearch('query $i');
        }
        expect(library.searchHistory, hasLength(20));
        expect(library.searchHistory.first, 'query 24');

        await library.recordSearch('  QUERY 10  ');
        expect(library.searchHistory.first, 'QUERY 10');
        expect(library.searchHistory, hasLength(20));

        await library.removeSearch('query 10');
        expect(library.searchHistory.first, 'query 24');
        expect(searchTicks, greaterThan(0));

        final restored = await LocalLibrary.load();
        addTearDown(restored.dispose);
        expect(restored.searchHistory.first, 'query 24');

        await restored.clearSearchHistory();
        expect(restored.searchHistory, isEmpty);
      },
    );
  });
}
