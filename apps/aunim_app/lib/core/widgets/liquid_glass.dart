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
    this.darkMode,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color tint;
  final double borderRadius;
  final EdgeInsets padding;
  final bool? darkMode;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final dark = darkMode ?? context.isDark;
    final body = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [0, 0.48, 1],
              colors: [
                (dark ? const Color(0xFF1A1A1A) : Colors.white).withValues(
                  alpha: dark ? 0.82 : 0.82,
                ),
                tint.withValues(alpha: dark ? 0.2 : 0.12),
                (dark ? const Color(0xFF1A1A1A) : Colors.white).withValues(
                  alpha: dark ? 0.72 : 0.68,
                ),
              ],
            ),
            border: Border.all(
              color: (dark ? Colors.white : tint).withValues(
                alpha: dark ? 0.14 : 0.18,
              ),
              width: 1,
            ),
            borderRadius: radius,
            boxShadow: AppColors.softShadow(dark),
          ),
          child: Stack(
            children: [
              Padding(padding: padding, child: child),
              Positioned(
                top: 0,
                left: 18,
                right: 18,
                height: 1,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0),
                          Colors.white.withValues(alpha: dark ? 0.26 : 0.72),
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: PatientTokens.touchMin),
        child: LiquidGlassSurface(
          onTap: onPressed,
          tint: tint,
          borderRadius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: tint == AppColors.red ? AppColors.red : context.accentText,
              fontWeight: FontWeight.w700,
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

class LiquidGlassAppBar extends StatelessWidget implements PreferredSizeWidget {
  const LiquidGlassAppBar({
    super.key,
    this.leading,
    this.title,
    this.actions = const [],
    this.centerTitle = false,
  });

  final Widget? leading;
  final Widget? title;
  final List<Widget> actions;
  final bool centerTitle;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return AppBar(
      leading: leading,
      title: title,
      actions: actions,
      centerTitle: centerTitle,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      flexibleSpace: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  (dark ? AppColors.darkCard : Colors.white).withValues(
                    alpha: dark ? 0.84 : 0.82,
                  ),
                  AppColors.orange.withValues(alpha: dark ? 0.12 : 0.08),
                  (dark ? AppColors.darkBg : Colors.white).withValues(
                    alpha: dark ? 0.78 : 0.72,
                  ),
                ],
              ),
              border: Border(
                bottom: BorderSide(
                  color: (dark ? Colors.white : AppColors.orange).withValues(
                    alpha: dark ? 0.12 : 0.14,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LiquidGlassIconButton extends StatelessWidget {
  const LiquidGlassIconButton({
    super.key,
    required this.onPressed,
    required this.icon,
    this.label,
    this.tint = AppColors.orange,
  });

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
        child: Center(child: Icon(icon, size: 54, color: context.accentText)),
      ),
    ),
  );
}

/// Floating, translucent bottom navigation: a rounded glass pill that sits above the screen edge.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.iconSize = 30,
  });

  final List<(IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: LiquidGlassSurface(
          borderRadius: 32,
          child: SizedBox(
            height: 84 + (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 32),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == selected,
                        label: items[i].$2,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: () => onSelected(i),
                          child: Container(
                            decoration: BoxDecoration(
                              color: i == selected
                                  ? (dark
                                        ? AppColors.darkTint
                                        : AppColors.peach)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  items[i].$1,
                                  size: iconSize,
                                  color: i == selected
                                      ? context.accentText
                                      : context.inkSoft,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  items[i].$2,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.labelMedium?.copyWith(
                                    fontWeight: i == selected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: i == selected
                                        ? context.accentText
                                        : context.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
