// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/domain/library_search_query.dart';
import '../utils/extensions/custom_extensions.dart';
import '../utils/platform/platform_runtime.dart';
import 'ios/apple_glass_search.dart';
import 'ios/apple_glass_toolbar.dart';
import 'selection_action_bar.dart';

enum SearchFieldHintBehavior { auto, forceHint, forceLabel }

class SearchField extends HookWidget {
  const SearchField({
    super.key,
    this.onChanged,
    this.onClose,
    this.closesOnBack = false,
    this.initialText,
    this.onSubmitted,
    this.labelText,
    this.hintText,
    this.autofocus = true,
    this.actions,
    this.highlightDsl = false,
    this.hintBehavior = SearchFieldHintBehavior.auto,
    this.controller,
    this.focusNode,
  });
  final String? labelText;
  final String? hintText;
  final String? initialText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String?>? onChanged;
  final ValueChanged<String?>? onSubmitted;
  final VoidCallback? onClose;

  /// For a search opened from a button: Android's Back closes it before it
  /// leaves the page, and so does the arrow in the field. A selection made in
  /// the results is cleared first. A field that is always there keeps its
  /// magnifier: the only arrow is the page's own.
  final bool closesOnBack;
  final bool autofocus;
  final List<Widget>? actions;

  /// Highlight recognized DSL prefixes in the theme accent.
  final bool highlightDsl;

  final SearchFieldHintBehavior hintBehavior;

  @override
  Widget build(BuildContext context) {
    final ownController = useMemoized<TextEditingController?>(() {
      if (controller != null) return null;
      return highlightDsl
          ? DslSearchController(text: initialText)
          : TextEditingController(text: initialText);
    }, [highlightDsl, controller]);
    useEffect(() => ownController?.dispose, [ownController]);
    final textController = controller ?? ownController!;

    final ownFocusNode = useFocusNode();
    final effectiveFocusNode = focusNode ?? ownFocusNode;
    useListenable(effectiveFocusNode);
    // Without a close button, one to clear the text while there is any.
    final clearable = useListenableSelector(
      textController,
      () => onClose == null && textController.text.isNotEmpty,
    );
    useEffect(() {
      if (!isAndroidRuntime || !autofocus) return null;
      // Autofocus gives way to what the page focused before, as it does after
      // coming back from a title: the search opened without a keyboard.
      var closed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!closed) effectiveFocusNode.requestFocus();
      });
      return () => closed = true;
    }, const []);

    void closeAction() {
      textController.clear();
      onClose?.call();
      onChanged?.call(null);
      onSubmitted?.call(null);
    }

    void clearAction() {
      closeAction();
      effectiveFocusNode.requestFocus();
    }

    final showsArrow = closesOnBack && effectiveFocusNode.hasFocus;
    void prefixAction() {
      if (showsArrow) {
        effectiveFocusNode.unfocus();
        closeAction();
      } else {
        effectiveFocusNode.requestFocus();
      }
    }

    final unfocusedText = labelText ?? context.l10n.search;
    final focusedText = hintText ?? unfocusedText;
    final (
      String? decorationLabel,
      String? decorationHint,
    ) = switch (hintBehavior) {
      SearchFieldHintBehavior.auto => (unfocusedText, hintText),
      SearchFieldHintBehavior.forceHint => (
        null,
        effectiveFocusNode.hasFocus ? focusedText : unfocusedText,
      ),
      SearchFieldHintBehavior.forceLabel => (
        effectiveFocusNode.hasFocus ? focusedText : unfocusedText,
        null,
      ),
    };

    final closeIcon = onClose != null
        ? IconButton(
            tooltip: context.l10n.close,
            onPressed: closeAction,
            icon: const Icon(FluentIcons.dismiss_24_regular),
          )
        : clearable
        ? IconButton(
            tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
            onPressed: clearAction,
            icon: const Icon(FluentIcons.dismiss_24_regular),
          )
        : null;

    Widget fallback(BuildContext context) => TextField(
      onChanged: onChanged,
      // Titles are not dictionary words; autocorrect would rewrite them.
      autocorrect: false,
      enableSuggestions: false,
      smartQuotesType: SmartQuotesType.disabled,
      smartDashesType: SmartDashesType.disabled,
      textInputAction: TextInputAction.search,
      autofocus: autofocus,
      controller: textController,
      focusNode: effectiveFocusNode,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        isDense: true,
        // Android: Material's search bar, a filled pill without a label.
        filled: isAndroidRuntime ? true : null,
        fillColor: isAndroidRuntime
            ? context.theme.colorScheme.surfaceContainerHigh
            : null,
        border: isAndroidRuntime
            ? const OutlineInputBorder(
                borderSide: BorderSide.none,
                borderRadius: BorderRadius.all(Radius.circular(28)),
              )
            : const OutlineInputBorder(),
        labelText: isAndroidRuntime ? null : decorationLabel,
        hintText: isAndroidRuntime
            ? decorationHint ?? decorationLabel
            : decorationHint,
        prefixIcon: IconButton(
          tooltip: showsArrow ? context.l10n.back : context.l10n.search,
          icon: Icon(
            showsArrow
                ? FluentIcons.arrow_left_24_regular
                : FluentIcons.search_24_regular,
          ),
          onPressed: prefixAction,
        ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [...?actions, ?closeIcon],
        ),
      ),
    );

    if (isAndroidRuntime && closesOnBack && onClose != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && selectionBarsShown.value == 0) closeAction();
        },
        child: fallback(context),
      );
    }
    if (highlightDsl || context.usesDesktopShell) return fallback(context);
    return AppleGlassSearch(
      fallback: fallback,
      native: (context) => Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(
                left: 16 - kAppleGlassSearchBarSpacing,
              ),
              child: AppleGlassSearchControl.field(
                controller: textController,
                focusNode: effectiveFocusNode,
                autofocus: autofocus,
                label: unfocusedText,
                placeholder: decorationHint ?? decorationLabel ?? unfocusedText,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
              ),
            ),
          ),
          if (actions != null || onClose != null)
            const SizedBox(width: kAppleGlassFieldGap),
          ...?actions,
          if (onClose != null)
            AppleGlassToolbarButton(
              id: 'close-search',
              symbol: 'xmark',
              label: context.l10n.close,
              onPressed: closeAction,
              fallbackIcon: FluentIcons.dismiss_24_regular,
            ),
        ],
      ),
    );
  }
}

class DslSearchController extends TextEditingController {
  DslSearchController({super.text});

  static final RegExp _pattern = RegExp(
    '(^|[\\s,])(-?)(${librarySearchMetatagKeys.join('|')}):',
    caseSensitive: false,
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    final accent = base.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    final children = <TextSpan>[];
    var last = 0;
    for (final m in _pattern.allMatches(text)) {
      // Keep group(1), the leading boundary, outside the colored prefix.
      final keyStart = m.start + (m.group(1)?.length ?? 0);
      if (keyStart > last) {
        children.add(
          TextSpan(text: text.substring(last, keyStart), style: base),
        );
      }
      children.add(
        TextSpan(text: text.substring(keyStart, m.end), style: accent),
      );
      last = m.end;
    }
    if (last < text.length) {
      children.add(TextSpan(text: text.substring(last), style: base));
    }
    return TextSpan(style: base, children: children);
  }
}
