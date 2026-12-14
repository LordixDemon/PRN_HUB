import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prn_hub/src/ui/widgets/letterbox_thumbnail.dart';

/// A [width]×[height] RGBA frame: black outside `[left, width - right)`,
/// mid-grey picture inside.
Uint8List _frame(int width, int height, {int left = 0, int right = 0}) {
  final data = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final bar = x < left || x >= width - right;
      data[i] = data[i + 1] = data[i + 2] = bar ? 4 : 140;
      data[i + 3] = 255;
    }
  }
  return data;
}

void main() {
  group('letterboxContentFraction', () {
    test('finds the picture between symmetric side bars', () {
      final fraction = letterboxContentFraction(
        _frame(64, 36, left: 22, right: 22),
        64,
        36,
      );
      expect(fraction, closeTo(20 / 64, 0.001));
    });

    test('tolerates a column of difference between the bars', () {
      expect(
        letterboxContentFraction(_frame(64, 36, left: 21, right: 23), 64, 36),
        closeTo(20 / 64, 0.001),
      );
    });

    test('a full-width picture is not letterboxed', () {
      expect(letterboxContentFraction(_frame(64, 36), 64, 36), 1);
    });

    test('a dark edge on one side only is not a letterbox', () {
      expect(letterboxContentFraction(_frame(64, 36, left: 20), 64, 36), 1);
    });

    test('thin dark borders are ignored', () {
      expect(
        letterboxContentFraction(_frame(64, 36, left: 2, right: 2), 64, 36),
        1,
      );
    });

    test('an all-black frame is not letterboxed', () {
      expect(letterboxContentFraction(_frame(64, 36, left: 64), 64, 36), 1);
    });

    test('a short buffer is ignored instead of read out of range', () {
      expect(letterboxContentFraction(Uint8List(10), 64, 36), 1);
    });
  });

  group('LetterboxAwareThumbnail', () {
    testWidgets(
      'a letterboxed thumbnail keeps the picture and fills the bars',
      (tester) async {
        const url = 'https://cdn.example/vertical.jpg';
        LetterboxAwareThumbnail.debugRememberFraction(url, 0.32);
        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 320,
                height: 180,
                child: LetterboxAwareThumbnail(
                  imageUrl: url,
                  headers: {},
                  child: ColoredBox(key: Key('picture'), color: Colors.grey),
                ),
              ),
            ),
          ),
        );

        final clip = tester.widget<ClipRect>(
          find.ancestor(
            of: find.byKey(const Key('picture')),
            matching: find.byType(ClipRect),
          ),
        );
        final rect = clip.clipper!.getClip(const Size(320, 180));
        expect(rect.width, closeTo(320 * 0.32, 0.01));
        expect(rect.center, const Offset(160, 90));
        expect(find.byType(Image), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a regular thumbnail is shown unchanged', (tester) async {
      const url = 'https://cdn.example/landscape.jpg';
      LetterboxAwareThumbnail.debugRememberFraction(url, 1);
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: LetterboxAwareThumbnail(
            imageUrl: url,
            headers: {},
            child: ColoredBox(key: Key('picture'), color: Colors.grey),
          ),
        ),
      );
      expect(find.byType(ClipRect), findsNothing);
      expect(find.byType(Image), findsNothing);
    });
  });
}
