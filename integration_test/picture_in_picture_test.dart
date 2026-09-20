import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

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
    final entered = await channel.invokeMethod<bool>('enterPictureInPicture', {
      'width': 16,
      'height': 9,
    });

    expect(entered, isTrue);
  });
}
