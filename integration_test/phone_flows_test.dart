// Deterministic Phone walkthrough and native Android PiP check on a real
// Android device or emulator (not on TV):
//
//   flutter drive --profile --no-dds -d emulator-5554 \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/phone_flows_test.dart
//
// Fixture data and a fake video backend keep the walkthrough deterministic;
// layout, gestures, system UI, PiP channel, and text input path are real.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/app.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/ui/screens/shorts_screen.dart';
import 'package:prn_hub/src/ui/screens/tag_screen.dart';
import 'package:prn_hub/src/ui/screens/video_screen.dart';
import 'package:prn_hub/src/ui/widgets/app_navigation_bar.dart';
import 'package:prn_hub/src/ui/widgets/common.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fake_client.dart';
import '../test/support/fake_video_platform.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Deterministic phone flows', () {
    for (final textScale in const [1.0, 1.3]) {
      testWidgets('phone flows at text scale $textScale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        // Drive the keyboard's Done/Search action from the test; the device
        // keyboard itself is checked by hand.
        tester.testTextInput.register();
        addTearDown(tester.testTextInput.unregister);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        SharedPreferences.setMockInitialValues({});
        FakeVideoPlayerPlatform.install();
        final client = FakePornhubClient(
          tags: const ['blonde', 'pov', 'pov solo'],
          onFetchFilteredVideos: ({required filters, int page = 1}) async =>
              page > 2
              ? const []
              : List.generate(
                  24,
                  (i) => createTestVideo(200 + (page - 1) * 24 + i),
                ),
        );
        final library = await LocalLibrary.load();
        addTearDown(() {
          client.close();
          library.dispose();
        });

        Future<void> settle([int ms = 600]) async {
          // Spinners and network images never settle; pump fixed time instead.
          for (var i = 0; i < ms ~/ 100; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(tester.takeException(), isNull);
        }

        Future<void> tab(String label) async {
          await tester.tap(
            find.descendant(
              of: find.byType(AppNavigationBar),
              matching: find.text(label),
            ),
          );
          await settle();
        }

        await tester.pumpWidget(
          PrnHubApp(
            client: client,
            library: library,
            television: false,
            disposeDependencies: false,
          ),
        );
        await settle(1500);
        expect(find.byType(VideoCard), findsWidgets);

        // Every bottom destination renders.
        for (final label in const ['Категории', 'Shorts', 'Поиск', 'Моё']) {
          await tab(label);
        }
        await tab('Главная');

        // Video page, fullscreen in and out, back to the catalog.
        await tester.tap(find.byType(VideoCard).first);
        await settle(1500);
        expect(find.byType(VideoScreen), findsOneWidget);
        await tester.tap(find.byType(NativeVideoPlayer));
        await settle(300);
        await tester.tap(find.byTooltip('На весь экран'));
        await settle(1200);
        expect(
          tester
              .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
              .fullscreen,
          isTrue,
        );
        await tester.binding.handlePopRoute();
        await settle(1200);
        expect(
          tester
              .widget<NativeVideoPlayer>(find.byType(NativeVideoPlayer))
              .fullscreen,
          isFalse,
        );
        await tester.binding.handlePopRoute();
        await settle(1000);
        expect(find.byType(VideoScreen), findsNothing);

        // Category, then several tags in one input, then one more.
        await tab('Категории');
        await tester.tap(find.text('Природа').first);
        await settle(1200);
        expect(find.byType(TagScreen), findsOneWidget);
        final field = find.descendant(
          of: find.byType(TagScreen),
          matching: find.byType(TextField),
        );
        await tester.enterText(field, 'pov, #blonde');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(1000);
        expect(client.filterRequests.last.filters.category, 'Природа');
        expect(client.filterRequests.last.filters.tags, ['pov', 'blonde']);
        await tester.enterText(field, 'pov s');
        await settle(600);
        await tester.tap(find.widgetWithText(ActionChip, 'pov solo'));
        await settle(1000);
        expect(client.filterRequests.last.filters.tags, [
          'pov',
          'blonde',
          'pov solo',
        ]);
        expect(client.filterRequests.last.filters.category, 'Природа');
        await tester.binding.handlePopRoute();
        await settle(800);

        // Search.
        await tab('Поиск');
        final search = find.byType(TextField).hitTestable();
        await tester.enterText(search.first, 'sample');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(1200);
        expect(client.lastQuery, 'sample');
        expect(find.byType(VideoCard), findsWidgets);

        // Shorts: swipe to the next one.
        await tab('Shorts');
        await settle(1200);
        expect(find.byType(ShortsScreen), findsOneWidget);
        await tester.fling(
          find.byType(PageView).hitTestable().first,
          const Offset(0, -500),
          1500,
        );
        await settle(1200);

        // Library sections and settings.
        await tab('Моё');
        await tester.tap(find.textContaining('История'));
        await settle();
        await tab('Главная');
        await tester.tap(find.byTooltip('О приложении и данные'));
        await settle(800);
        // Phones get a bottom sheet.
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Очистить историю'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await settle(800);
        expect(find.byType(BottomSheet), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    }
  });

  group('Native Android Picture-in-Picture', () {
    testWidgets('native Android picture-in-picture channel is available', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ColoredBox(color: Colors.black)),
        ),
      );
      await tester.pumpAndSettle();

      const channel = MethodChannel('app.prnhub/picture_in_picture');
      final entered = await channel.invokeMethod<bool>(
        'enterPictureInPicture',
        {'width': 16, 'height': 9},
      );

      expect(entered, isTrue);
    });
  });
}
