import 'package:autocap_studio/app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpAtSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const ProviderScope(child: AutoCapApp()));
    await tester.pumpAndSettle();
  }

  testWidgets('renders desktop workstation at 1440x900 with undo shortcut', (
    tester,
  ) async {
    await pumpAtSize(tester, const Size(1440, 900));

    expect(find.byKey(const Key('desktop-workspace')), findsOneWidget);
    expect(find.text('V1'), findsOneWidget);
    expect(find.text('CC'), findsOneWidget);
    expect(find.text('A1'), findsOneWidget);
    expect(find.text('Style'), findsOneWidget);
    expect(find.text('Text'), findsOneWidget);
    expect(find.text('Mark'), findsOneWidget);

    await tester.tap(find.text('Mark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bottom-Right'));
    await tester.pumpAndSettle();

    expect(find.text('Box 1'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('Box 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in <Size>[const Size(390, 844), const Size(360, 740)]) {
    testWidgets('renders mobile workspace at ${size.width}x${size.height}', (
      tester,
    ) async {
      await pumpAtSize(tester, size);

      expect(find.byKey(const Key('mobile-workspace')), findsOneWidget);

      for (final label in <String>['Clips', 'Style', 'Text', 'Mark', 'Music']) {
        expect(find.text(label), findsOneWidget);
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
