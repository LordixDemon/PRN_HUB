import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/data/catalog_filters.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/screens/browse_screens.dart';
import 'package:prn_hub/src/ui/screens/tag_screen.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/tv_focus.dart';

import '../../support/fake_client.dart';
import '../../support/test_app.dart';

void main() {
  late FakePornhubClient client;
  late LocalLibrary library;

  setUp(() async {
    client = FakePornhubClient(
      categories: const ['Природа', 'Музыка', 'Путешествия'],
      tags: const ['nature', 'music', 'travel', 'city walk'],
      maxPages: 2,
    );
    library = await loadEmptyLibrary();
    addTearDown(client.close);
  });

  Future<void> openTagScreen(
    WidgetTester tester, {
    bool tv = false,
    List<String> tags = const ['nature'],
    String? category,
    TagVideoOpener? onOpenVideo,
  }) async {
    await pumpTestScreen(
      tester,
      TagScreen(
        initialTags: tags,
        initialCategory: category,
        client: client,
        library: library,
        onOpenVideo: onOpenVideo ?? (_, _) {},
      ),
      television: tv,
      useTvShortcuts: true,
      surfaceSize: const Size(960, 540),
      settle: true,
    );
  }

  Future<void> addTagInput(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.byTooltip('Добавить тег'));
    await tester.pumpAndSettle();
  }

  group('TagScreen Filters & Suggestions', () {
    testWidgets('batch tags preserve category, deduplicate and reload once', (
      tester,
    ) async {
      await openTagScreen(tester, category: 'Природа');
      final before = client.filterRequests.length;
      await addTagInput(tester, '#MUSIC, city   walk; NATURE');
      expect(client.filterRequests.length, before + 1);
      expect(client.filterRequests.last.filters.tags, [
        'nature',
        'MUSIC',
        'city walk',
      ]);
      expect(client.filterRequests.last.filters.category, 'Природа');
      expect(client.filterRequests.last.page, 1);
      expect(find.text('#MUSIC'), findsOneWidget);

      tester
          .widget<InputChip>(find.widgetWithText(InputChip, '#nature'))
          .onDeleted!();
      await tester.pumpAndSettle();
      expect(client.filterRequests.last.filters.tags, ['MUSIC', 'city walk']);
      expect(client.filterRequests.last.filters.category, 'Природа');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'category picker changes only category and clear cancels all filters',
      (tester) async {
        await openTagScreen(tester);
        await tester.tap(find.text('Выбрать категорию'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Природа'));
        await tester.pumpAndSettle();
        expect(client.filterRequests.last.filters.tags, ['nature']);
        expect(client.filterRequests.last.filters.category, 'Природа');

        tester
            .widget<InputChip>(find.widgetWithText(InputChip, '#nature'))
            .onDeleted!();
        await tester.pumpAndSettle();
        expect(client.filterRequests.last.filters.tags, isEmpty);
        expect(client.filterRequests.last.filters.category, 'Природа');

        final before = client.filterRequests.length;
        await tester.tap(find.byTooltip('Сбросить фильтры'));
        await tester.pumpAndSettle();
        expect(client.filterRequests.length, before);
        expect(find.byType(InputChip), findsNothing);
        expect(find.text('Выберите категорию или теги'), findsOneWidget);
      },
    );

    testWidgets('changing filters resets scroll before showing new results', (
      tester,
    ) async {
      await openTagScreen(tester);
      final submit = tester
          .widget<TextField>(find.byType(TextField))
          .onSubmitted!;
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(500);
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));

      submit('music');
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(client.filterRequests.last.page, 1);
      expect(client.filterRequests.last.filters.tags, ['nature', 'music']);
    });

    testWidgets(
      'old responses cannot restore a removed tag or overwrite results',
      (tester) async {
        await openTagScreen(tester);
        final gate = Completer<List<VideoSummary>>();
        client.nextFilteredDelay = gate;
        tester.widget<TextField>(find.byType(TextField)).onSubmitted!('music');
        await tester.pump();
        final old = client.filterRequests.last.filters;

        tester
            .widget<InputChip>(find.widgetWithText(InputChip, '#music'))
            .onDeleted!();
        await tester.pumpAndSettle();
        expect(old.tags, ['nature', 'music']);

        gate.complete([createTestVideo(999)]);
        await tester.pumpAndSettle();
        expect(find.text(createTestVideo(999).title), findsNothing);
        expect(client.filterRequests.last.filters.tags, ['nature']);
      },
    );

    testWidgets(
      'a suggestion keeps preceding batch tags even when the draft repeats one',
      (tester) async {
        await openTagScreen(tester, tags: const []);
        await tester.enterText(find.byType(TextField), 'music, travel, mus');
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ActionChip, 'music'));
        await tester.pumpAndSettle();
        expect(client.filterRequests.last.filters.tags, ['music', 'travel']);
      },
    );

    testWidgets('suggestions put prefix matches first and skip chosen tags', (
      tester,
    ) async {
      List<String> chips() => tester
          .widgetList<ActionChip>(find.byType(ActionChip))
          .map((chip) => (chip.label as Text).data!)
          .toList();

      await openTagScreen(tester, tags: const ['nature']);
      await tester.enterText(find.byType(TextField), 'tr');
      await tester.pumpAndSettle();
      expect(chips(), ['travel']);

      await tester.enterText(find.byType(TextField), 'a');
      await tester.pumpAndSettle();
      // No tag starts with "a"; inner matches follow in order, minus «nature».
      expect(chips(), ['city walk', 'travel']);
    });

    testWidgets(
      'category failure supports retry and cancelling preserves selection',
      (tester) async {
        await openTagScreen(tester, category: 'Природа');
        client.categoryFailure = true;
        await tester.tap(
          find.widgetWithIcon(OutlinedButton, Icons.grid_view_rounded),
        );
        await tester.pumpAndSettle();
        expect(find.text('Не удалось загрузить категории.'), findsOneWidget);

        client.categoryFailure = false;
        await tester.tap(find.widgetWithText(FilledButton, 'Повторить'));
        await tester.pumpAndSettle();
        expect(find.text('Путешествия'), findsOneWidget);

        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(client.filterRequests.last.filters.category, 'Природа');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'combining tags queries prefix suggestions and opens tapped video',
      (tester) async {
        final video = createTestVideo(
          0,
          id: 'feature-video',
          title: 'Feature video',
          tags: const ['fitness', 'solo'],
        );
        client
          ..tags = const ['fitness', 'solo']
          ..onFetchTaggedVideos =
              ({
                required List<String> tags,
                int page = 1,
                CatalogOrder order = CatalogOrder.featured,
              }) async => page == 1 ? [video] : const [];
        VideoSummary? openedVideo;

        await openTagScreen(
          tester,
          tags: const ['fitness'],
          onOpenVideo: (_, selected) => openedVideo = selected,
        );
        expect(find.text('#fitness'), findsOneWidget);

        await addTagInput(tester, 'solo');
        expect(client.lastTags, ['fitness', 'solo']);
        expect(client.lastTagPrefix, 's');
        expect(find.text('#fitness'), findsOneWidget);
        expect(find.text('#solo'), findsOneWidget);
        expect(find.text(video.title), findsOneWidget);

        await tester.tap(find.text(video.title));
        await tester.pump();
        expect(openedVideo?.id, video.id);

        tester
            .widget<InputChip>(find.widgetWithText(InputChip, '#fitness'))
            .onDeleted!();
        await tester.pumpAndSettle();
        expect(client.lastTags, hasLength(1));
      },
    );

    testWidgets(
      'removing the last tag on TV cancels results without an empty tag request',
      (tester) async {
        client.onFetchTaggedVideos =
            ({
              required List<String> tags,
              int page = 1,
              CatalogOrder order = CatalogOrder.featured,
            }) async => [createTestVideo(0)];

        await pumpTestScreen(
          tester,
          TagScreen(
            initialTags: const ['sample'],
            client: client,
            library: library,
            onOpenVideo: (_, _) {},
          ),
          television: true,
          wrapInScaffold: true,
          settle: true,
        );

        final calls = client.taggedCalls;
        final chip = tester.widget<InputChip>(find.byType(InputChip));
        expect(
          chip.onDeleted,
          isNull,
          reason: 'TV chip uses single focus stop',
        );
        chip.onPressed!();
        await tester.pumpAndSettle();
        expect(client.taggedCalls, calls);
        expect(find.byType(InputChip), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Phone Filters & Contextual Tags', () {
    testWidgets(
      'Phone HomeScreen opens modal bottom sheet filters cleanly at 360dp width',
      (tester) async {
        client.onFetchCatalog =
            ({
              required CatalogFilters filters,
              int page = 1,
              String? query,
            }) async => [createTestVideo(0)];

        await pumpTestScreen(
          tester,
          HomeScreen(client: client, library: library),
          wrapInScaffold: true,
          physicalSize: const Size(360, 640),
          settle: true,
        );

        await tester.tap(find.byTooltip('Фильтры каталога'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);

        await tester.ensureVisible(find.text('Домашнее'));
        await tester.tap(find.text('Домашнее'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Только HD'));
        await tester.tap(find.text('Только HD'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Применить'));
        await tester.pumpAndSettle();

        expect(
          client.lastCatalogFilters?.production,
          CatalogProduction.homemade,
        );
        expect(client.lastCatalogFilters?.hdOnly, isTrue);
        expect(find.text('Домашнее'), findsOneWidget);
        expect(find.text('Только HD'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TagScreen renders contextual related tags from catalog HTML on Phone at 360dp and 1.3x scale',
      (tester) async {
        client
          ..relatedTags = const ['solo girl', 'redhead']
          ..onFetchFilteredVideos =
              ({required CatalogFilters filters, int page = 1}) async => [
                createTestVideo(0),
              ];

        await pumpTestScreen(
          tester,
          TagScreen(
            initialTags: const ['solo'],
            client: client,
            library: library,
            onOpenVideo: (_, _) {},
          ),
          physicalSize: const Size(360, 640),
          textScale: 1.3,
          settle: true,
        );

        expect(find.widgetWithText(ActionChip, 'solo girl'), findsOneWidget);
        await tester.tap(find.widgetWithText(ActionChip, 'solo girl'));
        await tester.pumpAndSettle();
        expect(find.text('#solo girl'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SearchScreen shows recent search history, supports delete/clear, and keeps relatedTags with active category',
      (tester) async {
        await library.recordSearch('solo');
        await library.recordSearch('redhead');
        client.onRelatedTagsFor = (filters) =>
            filters.category == 'amateur' ? const ['amateur solo'] : const [];

        await pumpTestScreen(
          tester,
          SearchScreen(client: client, library: library),
          wrapInScaffold: true,
          physicalSize: const Size(360, 640),
          textScale: 1.3,
          settle: true,
        );

        expect(find.text('Недавние запросы'), findsOneWidget);
        expect(find.text('redhead'), findsOneWidget);
        expect(find.text('solo'), findsOneWidget);

        await tester.tap(find.text('solo'));
        await tester.pumpAndSettle();
        expect(client.lastQuery, 'solo');

        // Apply category filter via filters dialog and verify related tags remain.
        client.categories = const ['amateur'];
        await tester.tap(find.byTooltip('Фильтры поиска'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Все категории'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Все категории'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Amateur'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Применить'));
        await tester.pumpAndSettle();

        expect(find.widgetWithText(ActionChip, 'amateur solo'), findsOneWidget);

        // Clear search to return to recent searches and clear history.
        await tester.enterText(find.byType(TextField), '');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Очистить историю'));
        await tester.pumpAndSettle();
        expect(library.searchHistory, isEmpty);
        expect(find.text('Недавние запросы'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CategoriesScreen segment chips filter Lesbian, Gay, and VR categories cleanly',
      (tester) async {
        client.categories = const [
          'amateur',
          'amateur-gay',
          'gay',
          'fisting-lesbian',
          'lesbian',
          'vr',
          '180-1',
        ];

        await pumpTestScreen(
          tester,
          CategoriesScreen(client: client, library: library),
          wrapInScaffold: true,
          physicalSize: const Size(360, 640),
          textScale: 1.3,
          settle: true,
        );

        expect(find.text('Amateur'), findsOneWidget);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Gay'));
        await tester.pumpAndSettle();
        expect(find.text('Amateur · Gay'), findsOneWidget);
        expect(find.text('Gay'), findsWidgets);
        expect(find.text('Amateur'), findsNothing);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Lesbian'));
        await tester.pumpAndSettle();
        expect(find.text('Fisting · Lesbian'), findsOneWidget);
        expect(find.text('Amateur · Gay'), findsNothing);

        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'VR'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'VR'));
        await tester.pumpAndSettle();
        expect(find.text('VR 180°'), findsOneWidget);
        expect(find.text('Fisting · Lesbian'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LibraryScreen exposes followed creators tab with verified badge and opens CreatorScreen',
      (tester) async {
        const verifiedCreator = CreatorSummary(
          name: 'Sweetie Fox',
          pageUrl: 'https://rt.pornhub.com/model/sweetie-fox',
          kind: 'model',
          verified: true,
        );
        await library.toggleFollowCreator(verifiedCreator);
        client.defaultCreatorProfile = const CreatorProfile(
          creator: verifiedCreator,
          description: 'Bio',
          avatarUrl: '',
          coverUrl: '',
          videosUrl: 'https://rt.pornhub.com/model/sweetie-fox/videos',
        );

        await pumpTestScreen(
          tester,
          LibraryScreen(client: client, library: library),
          wrapInScaffold: true,
          physicalSize: const Size(360, 640),
          textScale: 1.3,
          settle: true,
        );

        expect(find.text('Авторы 1'), findsOneWidget);
        await tester.tap(find.text('Авторы 1'));
        await tester.pumpAndSettle();

        expect(find.text('Sweetie Fox'), findsOneWidget);
        expect(find.byIcon(Icons.verified_rounded), findsOneWidget);

        await tester.tap(find.text('Sweetie Fox'));
        await tester.pumpAndSettle();
        expect(find.text('В подписках'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TV Filter Bar & Pagination Retry', () {
    testWidgets(
      'TV keyboard: suggestions in the dialog and Done adds several tags',
      (tester) async {
        await openTagScreen(tester, tv: true, tags: const []);
        tester.testTextInput.register();
        addTearDown(tester.testTextInput.unregister);

        await tester.tap(find.byType(TvTextEntry));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'nat');
        await tester.pumpAndSettle();
        final chip = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ActionChip, 'nature'),
        );
        expect(chip, findsOneWidget);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(client.filterRequests.last.filters.tags, ['nature']);

        final entry = tester.widget<TvTextEntry>(find.byType(TvTextEntry));
        expect(entry.focusNode!.hasPrimaryFocus, isTrue);

        // «Готово» applies everything typed at once, without a "+" step.
        await tester.tap(find.byType(TvTextEntry));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'music, #travel');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(client.filterRequests.last.filters.tags, [
          'nature',
          'music',
          'travel',
        ]);
        expect(entry.controller.text, isEmpty);
        expect(entry.focusNode!.hasPrimaryFocus, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('TV: Up from a scrolled grid brings the filters back', (
      tester,
    ) async {
      await openTagScreen(tester, tv: true, tags: const ['nature']);
      bool inCard() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<VideoCard>() !=
          null;
      for (var i = 0; i < 8 && !inCard(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(inCard(), isTrue);

      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      // Focus on the first row with the filters scrolled out of view.
      position.jumpTo(240);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      expect(position.pixels, 0);
      expect(inCard(), isFalse);
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(focused.findAncestorWidgetOfExactType<SliverAppBar>(), isNull);
    });

    testWidgets('TV category button and picker activate with OK', (
      tester,
    ) async {
      await openTagScreen(tester, tv: true, category: 'Природа');
      final label = find.text('Изменить категорию');
      final node = Focus.of(tester.element(label));
      node.requestFocus();
      await tester.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      final category = find.text('Музыка');
      Focus.of(tester.element(category)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(client.filterRequests.last.filters.category, 'Музыка');
      expect(client.filterRequests.last.filters.tags, ['nature']);
    });

    testWidgets(
      'catalog next-page failure exposes a remote retry without an automatic retry loop',
      (tester) async {
        var failNextPage = true;
        client.onFetchVideos =
            ({
              int page = 1,
              String? category,
              String? query,
              CatalogOrder order = CatalogOrder.featured,
              String? period,
            }) async {
              if (page == 2 && failNextPage) {
                throw StateError('offline next page');
              }
              return List.generate(
                24,
                (i) => createTestVideo((page - 1) * 24 + i),
              );
            };

        await pumpTestScreen(
          tester,
          HomeScreen(client: client, library: library),
          television: true,
          wrapInScaffold: true,
          settle: true,
        );

        final scroll = tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .controller!;
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        for (var i = 0; i < 3; i++) {
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        expect(client.requestedPages, [1, 2]);
        expect(find.text('Повторить загрузку'), findsOneWidget);

        scroll.jumpTo(scroll.position.maxScrollExtent - 10);
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(client.requestedPages, [1, 2]);

        failNextPage = false;
        Focus.of(
          tester.element(find.text('Повторить загрузку')),
        ).requestFocus();
        await tester.pumpAndSettle();
        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(client.requestedPages, [1, 2, 2]);
        expect(find.text('Повторить загрузку'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
