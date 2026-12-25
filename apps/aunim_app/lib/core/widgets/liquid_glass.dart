import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme.dart';

/// A restrained glass material for high-priority mobile actions.
/// The blur is intentionally contained to the control, so the app keeps a clear
/// reading surface instead of turning the whole screen into glassmorphism.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.onTap,
    this.tint = AppColors.orange,
    this.borderRadius = 26,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color tint;
  final double borderRadius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final body = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.66),
                tint.withValues(alpha: 0.18),
                Colors.white.withValues(alpha: 0.32),
              ],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.2),
            boxShadow: [
              BoxShadow(color: tint.withValues(alpha: 0.16), blurRadius: 22, offset: const Offset(0, 10)),
              BoxShadow(color: Colors.white.withValues(alpha: 0.55), blurRadius: 3, offset: const Offset(0, -1)),
            ],
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(borderRadius: radius, onTap: onTap, child: body),
      ),
    );
  }
}

class LiquidGlassButton extends StatelessWidget {
  const LiquidGlassButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.tint = AppColors.orange,
    this.expand = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final Color tint;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 9)],
        Text(label),
      ],
    );
    return SizedBox(
      width: expand ? double.infinity : null,
      child: LiquidGlassSurface(
        onTap: onPressed,
        tint: tint,
        borderRadius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: tint == AppColors.red ? AppColors.red : AppColors.orangeDeep, fontWeight: FontWeight.w800),
          child: content,
        ),
      ),
    );
  }
}

class LiquidGlassIconButton extends StatelessWidget {
  const LiquidGlassIconButton({super.key, required this.onPressed, required this.icon, this.label, this.tint = AppColors.orange});

  final VoidCallback? onPressed;
  final IconData icon;
  final String? label;
  final Color tint;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: LiquidGlassSurface(
          onTap: onPressed,
          tint: tint,
          borderRadius: 999,
          child: SizedBox.square(
            dimension: 104,
            child: Center(child: Icon(icon, size: 54, color: Colors.white)),
          ),
        ),
      );
}
