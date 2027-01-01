// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// The pages `openDetailOnce` opened that were closed and still slide away.
final detailPagesLeaving = ValueNotifier<Set<Route<dynamic>>>(const {});

/// Around a page that holds a navigator of its own: while that one has a page
/// to go back to, a back is its page's. GoRouter counts only its own pages, so
/// a swipe on a plain one in there (Translation › Google Cloud, AI Translate,
/// drawing model) closed everything in the window at once.
class InnerPagesFirst extends StatelessWidget {
  const InnerPagesFirst({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The app's first page has nothing under it to go back to.
    final first = ModalRoute.of(context)?.isFirst ?? true;
    return Builder(
      builder: (inside) => NavigatorPopHandler(
        enabled: !first,
        onPopWithResult: (_) => _innerNavigator(inside)?.maybePop(),
        child: child,
      ),
    );
  }
}

/// The first navigator under [context]. Looked up only when a back is asked
/// for.
NavigatorState? _innerNavigator(BuildContext context) {
  NavigatorState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element is StatefulElement && element.state is NavigatorState) {
      found = element.state as NavigatorState;
      return;
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);
  return found;
}

/// Around a page others open over: it stays while one of them still slides
/// off it. Until that one is gone, a second back was meant for it too.
class StaysWhilePageLeaves extends StatelessWidget {
  const StaysWhilePageLeaves({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final navigator = Navigator.maybeOf(context);
    return ValueListenableBuilder(
      valueListenable: detailPagesLeaving,
      builder: (_, leaving, child) => PopScope<Object?>(
        canPop: !leaving.any((route) => identical(route.navigator, navigator)),
        child: child!,
      ),
      child: child,
    );
  }
}
