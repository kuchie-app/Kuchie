import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for UIKit's glass toolbars: keeps each one on screen as it was
/// last configured, and presses its buttons. Types into the glass search
/// field too.
class NativeToolbars {
  NativeToolbars(this._tester) {
    final messenger = _tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'dispose') bars.remove(call.arguments);
      if (call.method != 'create') return null;
      final arguments = call.arguments as Map;
      final id = arguments['id'] as int;
      if (arguments['viewType'] == _searchType) {
        _search = '$_searchType/$id';
        final channel = MethodChannel(_search!);
        messenger.setMockMethodCallHandler(channel, (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      if (arguments['viewType'] != _viewType) return null;
      bars[id] =
          const StandardMessageCodec().decodeMessage(
                ByteData.sublistView(arguments['params'] as Uint8List),
              )
              as Map<Object?, Object?>;
      final channel = MethodChannel('$_viewType/$id');
      messenger.setMockMethodCallHandler(channel, (call) async {
        bars[id] = call.arguments as Map<Object?, Object?>;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
  }

  static const _viewType = 'kuchie/apple_liquid_glass/toolbar';
  static const _searchType = 'kuchie/apple_glass/search';

  final WidgetTester _tester;
  final bars = <int, Map<Object?, Object?>>{};
  String? _search;

  static List<Map<Object?, Object?>> buttonsOf(Map<Object?, Object?> bar) => [
    for (final button in bar['actions']! as List)
      button as Map<Object?, Object?>,
  ];

  /// The bar with the button [id].
  MapEntry<int, Map<Object?, Object?>> _entryWith(String id) => bars.entries
      .singleWhere((bar) => buttonsOf(bar.value).any((b) => b['id'] == id));

  Map<Object?, Object?> barWith(String id) => _entryWith(id).value;

  /// The buttons of the bar with the button [id], in order.
  List<Object?> idsWith(String id) => [
    for (final button in buttonsOf(barWith(id))) button['id'],
  ];

  Map<Object?, Object?> button(String id) =>
      buttonsOf(barWith(id)).singleWhere((button) => button['id'] == id);

  bool has(String id) =>
      bars.values.any((bar) => buttonsOf(bar).any((b) => b['id'] == id));

  Future<void> _send(String channel, MethodCall call) async {
    await _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel,
      const StandardMethodCodec().encodeMethodCall(call),
      (_) {},
    );
    await _tester.pumpAndSettle();
  }

  Future<void> _sendToBarWith(String id, MethodCall call) =>
      _send('$_viewType/${_entryWith(id).key}', call);

  Future<void> press(String id) => _sendToBarWith(id, MethodCall('press', id));

  /// Picks [item] in the menu of the button [id].
  Future<void> choose(String id, String item) => _sendToBarWith(
    id,
    MethodCall('menuSelect', {'action': id, 'item': item}),
  );

  /// Types [text] into the search field opened last.
  Future<void> search(String text) =>
      _send(_search!, MethodCall('input', {'text': text}));
}
