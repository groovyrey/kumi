import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Wraps a card so it can be reached with a TV remote: D-pad focus draws a
/// ring, and the select button runs [onTap]. Touch devices still work
/// through the same tap.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.child,
    this.onTap,
    this.radius = 18,
    this.autofocus = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final bool autofocus;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius + 4),
            border: Border.all(
              color: _focused ? context.appOnSurface : Colors.transparent,
              width: 2.5,
            ),
          ),
          padding: const EdgeInsets.all(2.5),
          child: widget.child,
        ),
      ),
    );
  }
}
