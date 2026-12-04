import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// How long a page takes to animate in, and out when going back.
const kPageTransitionDuration = Duration(milliseconds: 380);
const kPageReverseTransitionDuration = Duration(milliseconds: 300);

/// The page every route uses: the new screen fades in while sliding a little from the right,
/// and the screen underneath drifts slightly left and dims, so moving between pages is visible
/// instead of an instant swap.
Page<void> appPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    name: state.name ?? state.uri.path,
    arguments: state.extra,
    child: child,
    transitionDuration: kPageTransitionDuration,
    reverseTransitionDuration: kPageReverseTransitionDuration,
    transitionsBuilder: _slideFade,
  );
}

final _enterOffset = Tween<Offset>(begin: const Offset(0.12, 0), end: Offset.zero);
final _exitOffset = Tween<Offset>(begin: Offset.zero, end: const Offset(-0.06, 0));
final _exitFade = Tween<double>(begin: 1, end: 0.6);

Widget _slideFade(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final enter = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  final exit = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  return SlideTransition(
    position: _exitOffset.animate(exit),
    child: FadeTransition(
      opacity: _exitFade.animate(exit),
      child: SlideTransition(
        position: _enterOffset.animate(enter),
        child: FadeTransition(opacity: enter, child: child),
      ),
    ),
  );
}
