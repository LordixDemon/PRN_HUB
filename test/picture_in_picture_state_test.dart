import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/core/picture_in_picture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('paints video-only state before requesting native PiP', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var nativeRequestReceived = false;
    messenger.setMockMethodCallHandler(PictureInPictureState.channel, (
      call,
    ) async {
      nativeRequestReceived = true;
      expectSync(call.method, 'enterPictureInPicture');
      expectSync(call.arguments, {'width': 1778, 'height': 1000});
      return true;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        PictureInPictureState.channel,
        null,
      ),
    );

    final state = PictureInPictureState.instance;
    final entry = state.enter(aspectRatio: 16 / 9);

    expect(state.phase, PictureInPicturePhase.preparing);
    expect(state.videoOnly, isTrue);
    expect(nativeRequestReceived, isFalse);

    await tester.pump();
    expect(await entry, isTrue);
    expect(nativeRequestReceived, isTrue);
    expect(state.phase, PictureInPicturePhase.active);

    await messenger.handlePlatformMessage(
      PictureInPictureState.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('pictureInPictureChanged', false),
      ),
      (_) {},
    );
    expect(state.phase, PictureInPicturePhase.inactive);
  });
}
