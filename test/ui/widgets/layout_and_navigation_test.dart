import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/screens/browse_screens.dart';
import 'package:prn_hub/src/ui/screens/tag_screen.dart';
import 'package:prn_hub/src/ui/widgets/app_navigation_bar.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/system_navigation_inset.dart';

import '../../support/fake_client.dart';
import '../../support/test_app.dart';

void main() {
  const responsiveVideo = VideoSummary(
    id: 'responsive-fixture',
    title: 'A deliberately long fixture title for responsive layout testing',
    pageUrl: 'https://example.test/video',
    thumbnailUrl: 'https://example.test/thumbnail.jpg',
    duration: '01:23:45',
    views: 12345678,
    rating: 98,
    ratingCount: 120,
    publishDate: '2026-01-01',
    tags: [],
    categories: [],
    performers: [],
    creator: CreatorSummary(
      name: 'A creator with a deliberately long display name',
      pageUrl: 'https://example.test/model/creator',
      verified: true,
    ),
  );

  group('Responsive Layout', () {
    for (final configuration in const [
      (size: Size(375, 812), textScale: 2.0, name: 'small phone large text'),
      (size: Size(360, 640), textScale: 1.0, name: 'narrow phone'),
      (size: Size(360, 640), textScale: 1.3, name: 'narrow phone larger text'),
      (size: Size(412, 915), textScale: 1.0, name: 'regular phone'),
      (size: Size(1280, 800), textScale: 1.0, name: 'landscape tablet'),
    ]) {
      testWidgets('video grid has no overflow on ${configuration.name}', (
        tester,
      ) async {
        await pumpTestScreen(
          tester,
          CustomScrollView(
            slivers: [
              VideoGridSliver(
                videos: const [responsiveVideo, responsiveVideo],
                progressFor: (_) => 0.5,
                onTap: (_) {},
              ),
            ],
          ),
          wrapInScaffold: true,
          physicalSize: configuration.size,
          textScale: configuration.textScale,
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(LinearProgressIndicator).first).height,
          3,
        );
      });
    }

    testWidgets('VideoCard renders VR badge alongside formatted duration', (
      tester,
    ) async {
      final vrVideo = responsiveVideo.copyWith(duration: '105:28', isVr: true);
      await pumpTestScreen(
        tester,
        CustomScrollView(
          slivers: [
            VideoGridSliver(videos: [vrVideo], onTap: (_) {}),
          ],
        ),
        wrapInScaffold: true,
        physicalSize: const Size(360, 640),
        textScale: 1.3,
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('VR'), findsOneWidget);
      expect(find.text('1:45:28'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final configuration in const [
      (size: Size(375, 812), textScale: 2.0, name: 'small phone large text'),
      (size: Size(360, 640), textScale: 1.0, name: 'narrow phone'),
      (size: Size(360, 640), textScale: 1.3, name: 'narrow phone larger text'),
      (size: Size(412, 915), textScale: 1.0, name: 'regular phone'),
      (size: Size(812, 375), textScale: 1.5, name: 'phone landscape'),
    ]) {
      testWidgets(
        'five destination navigation stays single-line on ${configuration.name}',
        (tester) async {
          await pumpTestScreen(
            tester,
            Scaffold(
              bottomNavigationBar: AppNavigationBar(
                selectedIndex: 2,
                onDestinationSelected: (_) {},
              ),
            ),
            physicalSize: configuration.size,
            textScale: configuration.textScale,
            disableAnimations: true,
          );

          expect(tester.takeException(), isNull);
          expect(find.text('Главная'), findsOneWidget);
          expect(find.text('Категории'), findsOneWidget);
          expect(find.text('Shorts'), findsOneWidget);
          expect(find.text('Поиск'), findsOneWidget);
          expect(find.text('Моё'), findsOneWidget);
          expect(tester.getSize(find.text('Категории')).height, lessThan(22));
        },
      );
    }
  });

  group('SystemNavigationInset', () {
    const childKey = ValueKey('content');
    const panelKey = ValueKey('system-navigation-button-panel');

    Widget buildInsetFixture({required bool usesOnScreenButtons}) => MediaQuery(
      data: const MediaQueryData(
        size: Size(400, 800),
        padding: EdgeInsets.only(bottom: 32),
        viewPadding: EdgeInsets.only(bottom: 32),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SystemNavigationInset(
          usesOnScreenButtons: usesOnScreenButtons,
          child: const ColoredBox(key: childKey, color: Colors.black),
        ),
      ),
    );

    testWidgets('reserves a fixed panel for on-screen navigation buttons', (
      tester,
    ) async {
      configureTestView(tester, size: const Size(400, 800));
      await tester.pumpWidget(buildInsetFixture(usesOnScreenButtons: true));

      expect(find.byKey(panelKey), findsOneWidget);
      expect(tester.getSize(find.byKey(panelKey)).height, 32);
      expect(tester.getSize(find.byKey(childKey)).height, 768);
    });

    testWidgets('does not add a panel in gesture navigation mode', (
      tester,
    ) async {
      configureTestView(tester, size: const Size(400, 800));
      await tester.pumpWidget(buildInsetFixture(usesOnScreenButtons: false));

      expect(find.byKey(panelKey), findsNothing);
      expect(tester.getSize(find.byKey(childKey)).height, 800);
    });
  });

  group('App Shell & Categories Navigation', () {
    testWidgets('app opens directly into the native catalog', (tester) async {
      final client = FakePornhubClient(
        categories: const [],
        defaultShorts: const [],
        onFetchVideos:
            ({
              page = 1,
              category,
              query,
              order = CatalogOrder.featured,
              period,
            }) async => const [],
      );
      addTearDown(client.close);

      await pumpPrnHubApp(tester, client: client);

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        find.byType(CategoriesScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(SearchScreen, skipOffstage: false), findsOneWidget);
      expect(find.byType(LibraryScreen, skipOffstage: false), findsOneWidget);
      expect(find.text('PRN HUB', findRichText: true), findsNothing);
      expect(find.text('Смотреть сейчас'), findsNothing);
      expect(find.text('Главная'), findsOneWidget);
      expect(find.text('Категории'), findsOneWidget);
      expect(find.text('Shorts'), findsOneWidget);
      expect(find.text('Поиск'), findsOneWidget);
      expect(find.text('Моё'), findsOneWidget);
      expect(find.textContaining('18'), findsNothing);
      final homeAppBar = tester.widget<SliverAppBar>(
        find.byType(SliverAppBar).first,
      );
      expect(homeAppBar.pinned, isTrue);
      expect(homeAppBar.floating, isFalse);

      await tester.tap(find.text('Shorts'));
      await tester.pumpAndSettle();
      expect(find.text('Shorts пока нет'), findsOneWidget);
      expect(find.text('Shorts'), findsOneWidget);

      await tester.tap(find.text('Поиск'));
      await tester.pumpAndSettle();
      expect(find.text('Название, тег или автор'), findsOneWidget);
      expect(find.text('Поиск'), findsOneWidget);

      await tester.tap(find.text('Категории'));
      await tester.pumpAndSettle();
      expect(find.text('Фильтр категорий'), findsOneWidget);
      expect(find.text('Категории'), findsOneWidget);

      await tester.tap(find.text('Моё'));
      await tester.pumpAndSettle();
      expect(find.text('Моё'), findsOneWidget);
    });

    testWidgets('tapping a category opens TagScreen with formatted title', (
      tester,
    ) async {
      final client = FakePornhubClient(
        categories: const ['60fps-1', 'big-ass'],
        onFetchVideos:
            ({
              page = 1,
              category,
              query,
              order = CatalogOrder.featured,
              period,
            }) async => const [],
      );
      addTearDown(client.close);

      await pumpPrnHubApp(tester, client: client, television: false);

      await tester.tap(find.text('Категории'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '60 fps');
      await tester.pumpAndSettle();
      expect(find.text('60 FPS'), findsOneWidget);
      expect(find.text('Big Ass'), findsNothing);

      await tester.tap(find.text('60 FPS'));
      await tester.pumpAndSettle();
      expect(find.byType(TagScreen), findsOneWidget);
      expect(find.text('Категория: 60 FPS'), findsOneWidget);
    });
  });
}
