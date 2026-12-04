import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuchie/src/widgets/ios/apple_glass_surface.dart';
import 'package:material_ui/material_ui.dart';

/// The reader's page counter is a short pill; a fixed 32 pt corner does not
/// round it into a capsule.
void main() {
  testWidgets(
    'a capsule glass surface asks the native view for capsule corners',
    (tester) async {
      final params = <Map<Object?, Object?>>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method != 'create') return null;
        final args = call.arguments as Map;
        params.add(
          const StandardMessageCodec().decodeMessage(
                ByteData.sublistView(args['params'] as Uint8List),
              )
              as Map<Object?, Object?>,
        );
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Column(
            children: [
              AppleGlassSurface(capsule: true, child: Text('2 / 17')),
              AppleGlassSurface(child: Text('Sheet')),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(params, hasLength(2));
      expect(params.first['capsule'], true);
      expect(params.last.containsKey('capsule'), isFalse);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );
}
