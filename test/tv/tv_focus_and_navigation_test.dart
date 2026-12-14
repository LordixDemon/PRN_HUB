import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/ui/screens/browse_screens.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/app_navigation_bar.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:prn_hub/src/ui/widgets/tv_focus.dart';
import 'package:prn_hub/src/ui/widgets/tv_navigation_rail.dart';

import '../support/fake_client.dart';
import '../support/fake_video_platform.dart';
import '../support/test_app.dart';

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return ((a > b ? a : b) + 0.05) / ((a < b ? a : b) + 0.05);
}

String? _focusedVideoId() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<VideoCard>()
    ?.video
    .id;

Future<void> _remote(WidgetTester tester, LogicalKeyboardKey key) =>
    sendRemoteKey(tester, key, settleDelay: const Duration(milliseconds: 220));

void main() {
  late FakeVideoPlayerPlatform platform;

  setUp(() {
    platform = FakeVideoPlayerPlatform.install();
  });

  group('Focus Readability', () {
    Future<void> pumpCardHost(
      WidgetTester tester,
      Widget child, {
      bool tv = true,
    }) => pumpTestScreen(
      tester,
      Center(child: SizedBox(width: 215, child: child)),
      television: tv,
      wrapInScaffold: true,
    );

    testWidgets('remote focus never paints over video captions or moves them', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pumpCardHost(
        tester,
        TestGridCell(
          child: VideoCard(
            video: createTestVideo(0),
            focusNode: focus,
            onTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final captions = find.descendant(
        of: find.byType(VideoCard),
        matching: find.byType(Text),
      );
      final before = [
        for (final element in captions.evaluate())
          tester.getRect(find.byElementPredicate((e) => e == element)),
      ];

      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);

      final frame = tester.getRect(find.byType(TvFocusFrame));
      final decoration =
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: find.byType(TvFocusFrame),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      final safe = frame.deflate(
        decoration.border!.dimensions.resolve(TextDirection.ltr).left + 1,
      );
      var index = 0;
      for (final element in captions.evaluate()) {
        final caption = find.byElementPredicate((e) => e == element);
        final rect = tester.getRect(caption);
        expect(rect, before[index++], reason: 'Focus must not shift captions.');
        expect(safe.contains(rect.topLeft), isTrue);
        expect(safe.contains(rect.bottomRight), isTrue);
      }
      expect(tester.takeException(), isNull);
      await unmountApp(tester);
    });

    for (final selected in [false, true]) {
      testWidgets('focused chip remains readable, selected=$selected', (
        tester,
      ) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await pumpCardHost(
          tester,
          TvFocusFrame(
            child: ChoiceChip(
              focusNode: focus,
              selected: selected,
              label: const Text('Путешествия'),
              onSelected: (_) {},
            ),
          ),
        );
        focus.requestFocus();
        await tester.pumpAndSettle();

        final text = tester.renderObject<RenderParagraph>(
          find.text('Путешествия'),
        );
        final theme = Theme.of(tester.element(find.byType(ChoiceChip)));
        final fill =
            tester.widget<Ink>(find.byType(Ink).first).decoration
                as ShapeDecoration;
        final background = Color.alphaBlend(
          theme.focusColor,
          Color.alphaBlend(fill.color!, theme.colorScheme.surface),
        );
        expect(
          _contrast(text.text.style!.color!, background),
          greaterThan(4.5),
        );
        if (selected) {
          expect(
            _contrast(theme.chipTheme.checkmarkColor!, background),
            greaterThan(4.5),
          );
        }

        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          _contrast(
            text.text.style!.color!,
            Color.alphaBlend(theme.highlightColor, background),
          ),
          greaterThan(4.5),
          reason: 'The remote press overlay must preserve label contrast.',
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(text.didExceedMaxLines, isFalse);
        expect(tester.takeException(), isNull);
        await unmountApp(tester);
      });
    }

    testWidgets('mobile focus wrapper preserves the original content bounds', (
      tester,
    ) async {
      await pumpCardHost(
        tester,
        const TvFocusFrame(child: Text('Название')),
        tv: false,
      );
      expect(
        tester.getRect(find.byType(TvFocusFrame)),
        tester.getRect(find.text('Название')),
      );
    });
  });

  group('Layout & Navigation', () {
    Future<FakePornhubClient> openTvApp(
      WidgetTester tester, {
      Size size = const Size(960, 540),
    }) async {
      final client = FakePornhubClient();
      addTearDown(client.close);
      await pumpPrnHubApp(
        tester,
        client: client,
        television: true,
        surfaceSize: size,
      );
      return client;
    }

    for (final size in [
      const Size(960, 540),
      const Size(1280, 720),
      const Size(1920, 1080),
    ]) {
      testWidgets('TV layout and remote destinations at $size', (tester) async {
        await openTvApp(tester, size: size);
        expect(find.byType(TvNavigationRail), findsOneWidget);
        expect(find.byType(AppNavigationBar), findsNothing);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV menu 0');

        await _remote(tester, LogicalKeyboardKey.arrowDown);
        await _remote(tester, LogicalKeyboardKey.select);
        expect(
          tester
              .widget<TvNavigationRail>(find.byType(TvNavigationRail))
              .selectedIndex,
          1,
        );
        // OK on a destination moves focus into that page's content.
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          isNot(startsWith('TV menu')),
        );

        await _remote(tester, LogicalKeyboardKey.escape);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV menu 1');
        await _remote(tester, LogicalKeyboardKey.escape);
        expect(
          tester
              .widget<TvNavigationRail>(find.byType(TvNavigationRail))
              .selectedIndex,
          0,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('left from the first catalog column returns to the sidebar', (
      tester,
    ) async {
      await openTvApp(tester);
      await _remote(tester, LogicalKeyboardKey.arrowRight);
      await _remote(tester, LogicalKeyboardKey.arrowDown);
      final card = _focusedVideoId();
      expect(card, isNotNull);

      await _remote(tester, LogicalKeyboardKey.arrowLeft);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        startsWith('TV menu'),
      );
      await _remote(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedVideoId(), card);
      expect(tester.takeException(), isNull);
    });

    testWidgets('left from a section lands on that section in the sidebar', (
      tester,
    ) async {
      await openTvApp(tester);
      for (var i = 0; i < 3; i++) {
        await _remote(tester, LogicalKeyboardKey.arrowDown);
      }
      await _remote(tester, LogicalKeyboardKey.select);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot(startsWith('TV menu')),
      );
      // The search bar sits level with «Главная»; ← must still pick «Поиск».
      await _remote(tester, LogicalKeyboardKey.arrowLeft);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV menu 3');
      expect(tester.takeException(), isNull);
    });

    testWidgets('remote opens a video and restores the exact catalog card', (
      tester,
    ) async {
      await openTvApp(tester);
      await _remote(tester, LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 6 && _focusedVideoId() == null; i++) {
        await _remote(tester, LogicalKeyboardKey.arrowDown);
      }
      final selected = _focusedVideoId();
      expect(selected, isNotNull);

      await _remote(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VideoScreen), findsOneWidget);
      expect(
        tester
            .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
            .fullscreen,
        isTrue,
      );
      expect(platform.playing[platform.latestId], isTrue);

      await _remote(tester, LogicalKeyboardKey.escape);
      expect(
        tester
            .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
            .fullscreen,
        isFalse,
      );
      await _remote(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(VideoScreen), findsNothing);
      expect(_focusedVideoId(), selected);
      expect(tester.takeException(), isNull);
      await unmountApp(tester);
    });

    testWidgets('Android system back pops one level per press', (tester) async {
      // On Android TV the remote's Back arrives as a system back (popRoute),
      // not only as a key event; each press must unwind exactly one level.
      Future<void> systemBack() async {
        // ignore: invalid_use_of_protected_member
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await openTvApp(tester);
      await _remote(tester, LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 6 && _focusedVideoId() == null; i++) {
        await _remote(tester, LogicalKeyboardKey.arrowDown);
      }
      final selected = _focusedVideoId();
      expect(selected, isNotNull);

      await _remote(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VideoScreen), findsOneWidget);

      await systemBack();
      expect(find.byType(VideoScreen), findsOneWidget);
      await systemBack();
      expect(find.byType(VideoScreen), findsNothing);
      expect(_focusedVideoId(), selected);

      await systemBack();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV menu 0');
      expect(
        tvShortcuts.keys.whereType<SingleActivator>().map((a) => a.trigger),
        isNot(contains(LogicalKeyboardKey.goBack)),
      );
      expect(tester.takeException(), isNull);
      await unmountApp(tester);
    });

    testWidgets(
      'holding down through the catalog scrolls and loads another page',
      (tester) async {
        final client = await openTvApp(tester);
        await _remote(tester, LogicalKeyboardKey.arrowRight);
        for (var i = 0; i < 20; i++) {
          await _remote(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(_focusedVideoId(), isNotNull);
        expect(client.lastHomePage, greaterThan(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('search opens on OK and submits using the TV keyboard action', (
      tester,
    ) async {
      final client = await openTvApp(tester);
      for (var i = 0; i < 3; i++) {
        await _remote(tester, LogicalKeyboardKey.arrowDown);
      }
      await _remote(tester, LogicalKeyboardKey.select);
      await _remote(tester, LogicalKeyboardKey.arrowRight);
      await _remote(tester, LogicalKeyboardKey.select);
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'sample');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(client.lastQuery, 'sample');
      expect(find.byType(AlertDialog), findsNothing);

      await _remote(tester, LogicalKeyboardKey.arrowDown);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'clearing the TV search removes old results and resets the query',
      (tester) async {
        final client = FakePornhubClient();
        final library = await loadEmptyLibrary();
        addTearDown(client.close);

        await pumpTestScreen(
          tester,
          SearchScreen(client: client, library: library),
          television: true,
          wrapInScaffold: true,
          settle: true,
        );

        await tester.tap(find.byType(TvTextEntry));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'sample');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('Найдите нужное'), findsNothing);

        await tester.tap(find.byType(TvTextEntry));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('Найдите нужное'), findsOneWidget);
        expect(client.requestedPages, [1]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('library switches sections and settings open as a dialog', (
      tester,
    ) async {
      await openTvApp(tester);
      for (var i = 0; i < 4; i++) {
        await _remote(tester, LogicalKeyboardKey.arrowDown);
      }
      await _remote(tester, LogicalKeyboardKey.select);
      expect(find.textContaining('Сохранённые'), findsWidgets);
      expect(find.textContaining('История'), findsWidgets);

      await _remote(tester, LogicalKeyboardKey.arrowRight);
      await _remote(tester, LogicalKeyboardKey.arrowRight);
      await _remote(tester, LogicalKeyboardKey.select);
      expect(find.textContaining('История'), findsWidgets);

      await _remote(tester, LogicalKeyboardKey.escape);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV menu 4');
      for (var i = 0; i < 4; i++) {
        await _remote(tester, LogicalKeyboardKey.arrowUp);
      }
      // Settings sit at the bottom of the sidebar, below «Моё».
      for (
        var i = 0;
        i < 8 &&
            FocusManager.instance.primaryFocus?.debugLabel != 'TV settings';
        i++
      ) {
        await _remote(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV settings');

      await _remote(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      // The sidebar item is labelled «Настройки» too; check the dialog title.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Настройки'),
        ),
        findsOneWidget,
      );
      await _remote(tester, LogicalKeyboardKey.escape);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'confirmed history deletion returns remote focus to the surviving section chip',
      (tester) async {
        final client = FakePornhubClient();
        final library = await loadEmptyLibrary();
        addTearDown(client.close);
        await library.recordOpened(createTestVideo(0));

        await pumpTestScreen(
          tester,
          LibraryScreen(client: client, library: library),
          television: true,
          wrapInScaffold: true,
          settle: true,
        );

        final historyChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'История 1'),
        );
        historyChip.focusNode!.requestFocus();
        await tester.pump();
        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.arrowUp,
          settleDelay: const Duration(milliseconds: 300),
        );
        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        expect(find.text('Очистить историю?'), findsOneWidget);

        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          settleDelay: const Duration(milliseconds: 300),
        );
        await sendRemoteKey(
          tester,
          LogicalKeyboardKey.select,
          settleDelay: const Duration(milliseconds: 300),
        );
        await tester.pumpAndSettle();
        expect(library.history, isEmpty);
        expect(find.byTooltip('Очистить раздел'), findsNothing);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'История 0'))
              .focusNode!
              .hasPrimaryFocus,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
