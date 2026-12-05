import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_mode/reader_zoom_view.dart';
import 'package:material_ui/material_ui.dart';

/// The strip reader zoomed to three times the size, the paged one to twice.
void main() {
  testWidgets('a double tap shows the strip at twice its size, then back', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var scale = 1.0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderZoomView(
          controller: controller,
          scrollAxis: Axis.vertical,
          maxScale: 5,
          minScale: 1,
          pinchEnabled: true,
          doubleTapToZoom: true,
          onScaleChanged: (value) => scale = value,
          child: ListView(
            controller: controller,
            children: const [SizedBox(height: 4000)],
          ),
        ),
      ),
    );

    Future<void> doubleTap() async {
      await tester.tapAt(const Offset(200, 300));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(200, 300));
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(scale, closeTo(2, .001));
    await doubleTap();
    expect(scale, closeTo(1, .001));
  });
}
