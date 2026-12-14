// Dedicated Android TV frame-timing benchmark for catalog focus & scrolling:
//
//   flutter drive --profile -d <tv-device-id> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/tv_performance_test.dart
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/app.dart';
import 'package:prn_hub/src/core/native_platform.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fake_client.dart';
import 'support/integration_helpers.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TV catalog focus and scrolling frame timings', (tester) async {
    await DeviceProfile.initialize();
    expect(DeviceProfile.isTelevision, isTrue);
    SharedPreferences.setMockInitialValues({});
    final client = FakePornhubClient(
      onFetchVideos:
          ({
            int page = 1,
            String? category,
            String? query,
            CatalogOrder order = CatalogOrder.featured,
            String? period,
          }) async => page > 5
          ? const []
          : List.generate(
              24,
              (i) => createTestVideo(
                (page - 1) * 24 + i,
                // A distinct URL per card, as in a real catalog: image decoding
                // and per-thumbnail work are not hidden behind one cached image.
                thumbnailUrl:
                    '$flutterSampleThumbUrl?card=${(page - 1) * 24 + i}',
              ),
            ),
    );
    final library = await LocalLibrary.load();
    addTearDown(() {
      client.close();
      library.dispose();
    });

    await tester.pumpWidget(
      PrnHubApp(client: client, library: library, disposeDependencies: false),
    );
    await tester.pump(const Duration(seconds: 3));
    await sendKey(
      tester,
      LogicalKeyboardKey.arrowRight,
      settle: const Duration(milliseconds: 160),
    );
    await sendKey(
      tester,
      LogicalKeyboardKey.arrowDown,
      settle: const Duration(milliseconds: 160),
    );
    // Warm the shared neutral thumbnail and the first grid rows before sampling.
    await tester.pump(const Duration(seconds: 3));

    await binding.watchPerformance(() async {
      for (var row = 0; row < 15; row++) {
        await sendKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          settle: const Duration(milliseconds: 160),
        );
        await sendKey(
          tester,
          LogicalKeyboardKey.arrowLeft,
          settle: const Duration(milliseconds: 160),
        );
        await sendKey(
          tester,
          LogicalKeyboardKey.arrowDown,
          settle: const Duration(milliseconds: 160),
        );
      }
      for (var row = 0; row < 15; row++) {
        await sendKey(
          tester,
          LogicalKeyboardKey.arrowUp,
          settle: const Duration(milliseconds: 160),
        );
      }
    }, reportKey: 'catalog_frames');

    debugPrint('TV_PERF ${jsonEncode(binding.reportData!['catalog_frames'])}');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
