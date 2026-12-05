import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/features/manga_book/presentation/reader/widgets/reader_gesture_state.dart';

class _Strip extends HookConsumerWidget {
  const _Strip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useZoomStateReset(ref);
    return const SizedBox();
  }
}

/// Opening another chapter while zoomed in changed a provider as the old strip
/// unmounted, which Riverpod refuses.
void main() {
  testWidgets('a strip closed while zoomed in ends the zoom state', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Widget app(Widget child) =>
        UncontrolledProviderScope(container: container, child: child);

    await tester.pumpWidget(app(const _Strip()));
    container.read(readerIsZoomedInProvider.notifier).state = true;
    await tester.pumpWidget(app(const SizedBox()));
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(container.read(readerIsZoomedInProvider), isFalse);
  });

  testWidgets('a strip opened after a zoomed one starts without zoom', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(readerIsZoomedInProvider.notifier).state = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const _Strip()),
    );
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(container.read(readerIsZoomedInProvider), isFalse);
  });
}
