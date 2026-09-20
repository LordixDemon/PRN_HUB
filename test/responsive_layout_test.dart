import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/core/app_theme.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/widgets/app_navigation_bar.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';

void main() {
  const video = VideoSummary(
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
  );

  for (final configuration in const [
    (size: Size(375, 812), textScale: 2.0, name: 'small phone large text'),
    (size: Size(1280, 800), textScale: 1.0, name: 'landscape tablet'),
  ]) {
    testWidgets('video grid has no overflow on ${configuration.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = configuration.size;
      tester.platformDispatcher.textScaleFactorTestValue =
          configuration.textScale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                VideoGridSliver(
                  videos: const [video, video],
                  progressFor: (_) => 0.5,
                  onTap: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(LinearProgressIndicator).first).height,
        3,
      );
    });
  }

  for (final configuration in const [
    (size: Size(375, 812), textScale: 2.0, name: 'small phone large text'),
    (size: Size(812, 375), textScale: 1.5, name: 'phone landscape'),
  ]) {
    testWidgets(
      'five destination navigation stays single-line on ${configuration.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = configuration.size;
        tester.platformDispatcher.textScaleFactorTestValue =
            configuration.textScale;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              bottomNavigationBar: AppNavigationBar(
                selectedIndex: 2,
                onDestinationSelected: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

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
}
