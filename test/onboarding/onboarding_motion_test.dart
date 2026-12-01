import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/onboarding/presentation/onboarding_motion.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpFirstRun(
    WidgetTester tester, {
    required bool reduceMotion,
  }) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(402, 874),
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(
            body: OnboardingBackdrop(
              child: ListView(
                children: const [
                  OnboardingEntrance(child: Text('Welcome')),
                  FlyingKuchie(
                    title: Text("You're all set"),
                    subtitle: Text('Ready'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('Reduce Motion shows the finished first run with no frames', (
    tester,
  ) async {
    await pumpFirstRun(tester, reduceMotion: true);
    await tester.pump();

    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('Welcome').hitTestable(), findsOneWidget);
    expect(find.text("You're all set"), findsOneWidget);
  });

  testWidgets('every first-run animation ends, so the screen goes idle', (
    tester,
  ) async {
    await pumpFirstRun(tester, reduceMotion: false);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('Welcome').hitTestable(), findsOneWidget);
  });
}
