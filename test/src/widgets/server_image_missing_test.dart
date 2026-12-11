import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/widgets/server_image.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget image) => tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Center(child: Row(children: [image])),
      ),
    ),
  );

  testWidgets('a missing cover keeps the size of the others', (tester) async {
    await pump(tester, const ServerImage(imageUrl: '', size: Size(60, 80)));
    expect(tester.getSize(find.byType(ServerImage)), const Size(60, 80));
  });

  testWidgets('a missing image without a size stays an icon', (tester) async {
    await pump(tester, const ServerImage(imageUrl: ''));
    expect(tester.getSize(find.byType(ServerImage)), const Size.square(24));
  });

  testWidgets('a backdrop without its image stays blank', (tester) async {
    await pump(
      tester,
      const ServerImage(imageUrl: '', size: Size(60, 80), showNoImage: false),
    );
    expect(tester.getSize(find.byType(ServerImage)), const Size(60, 80));
    expect(find.byType(Icon), findsNothing);

    await pump(tester, const ServerImage(imageUrl: '', showNoImage: false));
    expect(find.byType(Icon), findsNothing);
  });
}
