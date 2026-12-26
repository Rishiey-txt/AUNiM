import 'package:flutter/material.dart';

import '../theme.dart';

/// An opaque, theme-aware surface for controls and navigation.
class SolidSurface extends StatelessWidget {
  const SolidSurface({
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
    final dark = darkMode ?? context.isDark;
    final radius = BorderRadius.circular(borderRadius);
    final surface = Material(
      color: dark ? AppColors.darkCard : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: dark ? Colors.white24 : tint.withValues(alpha: 0.22),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(padding: padding, child: child),
      ),
    );
    return onTap == null ? surface : Semantics(button: true, child: surface);
  }
}

class SolidButton extends StatelessWidget {
  const SolidButton({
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
        child: SolidSurface(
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

class SolidAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SolidAppBar({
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
      backgroundColor: dark ? AppColors.darkCard : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    );
  }
}

class SolidIconButton extends StatelessWidget {
  const SolidIconButton({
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
    child: SolidSurface(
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

/// Bottom navigation with an opaque surface.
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
        child: SolidSurface(
          borderRadius: 32,
          child: SizedBox(
            height:
                84 +
                (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 32),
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
