import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/ui/widgets/system_navigation_inset.dart';

void main() {
  const childKey = ValueKey('content');
  const panelKey = ValueKey('system-navigation-button-panel');

  void configureView(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Widget buildFixture({required bool usesOnScreenButtons}) {
    return MediaQuery(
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
  }

  testWidgets('reserves a fixed panel for on-screen navigation buttons', (
    tester,
  ) async {
    configureView(tester);
    await tester.pumpWidget(buildFixture(usesOnScreenButtons: true));

    expect(find.byKey(panelKey), findsOneWidget);
    expect(tester.getSize(find.byKey(panelKey)).height, 32);
    expect(tester.getSize(find.byKey(childKey)).height, 768);
  });

  testWidgets('does not add a panel in gesture navigation mode', (
    tester,
  ) async {
    configureView(tester);
    await tester.pumpWidget(buildFixture(usesOnScreenButtons: false));

    expect(find.byKey(panelKey), findsNothing);
    expect(tester.getSize(find.byKey(childKey)).height, 800);
  });
}
