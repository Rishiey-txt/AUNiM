import 'package:flutter/material.dart';

/// Design tokens taken from the AUNiM UI reference (warm cream + orange) and the D6 accessibility tokens.
class AppColors {
  static const orange = Color(0xFFF26A21);
  static const orangeDeep = Color(0xFFE5531A);
  static const orangeLight = Color(0xFFF89A4E);
  static const peach = Color(0xFFFFE8D6);
  static const peachSoft = Color(0xFFFFF3E8);
  static const cream = Color(0xFFFFF8F1);
  static const creamDeep = Color(0xFFFFF0E4);
  static const card = Colors.white;
  static const ink = Color(0xFF2A211C);
  static const inkSoft = Color(0xFF6F625A);
  static const line = Color(0xFFF1E2D4);
  static const green = Color(0xFF2E9E5B);
  static const greenSoft = Color(0xFFE3F5EA);
  static const red = Color(0xFFE0453A);
  static const redSoft = Color(0xFFFDE7E5);
  static const amber = Color(0xFFE79A1C);
  static const amberSoft = Color(0xFFFFF1D6);
  static const blue = Color(0xFF3D7BEA);
  static const blueSoft = Color(0xFFE6EEFD);
  static const purple = Color(0xFF8A5CF0);
  static const purpleSoft = Color(0xFFEFE8FE);

  // Dark mode (caregiver-selectable for patients, D6 contrast >= 7:1 on primary text).
  static const darkBg = Color(0xFF1C1612);
  static const darkCard = Color(0xFF2A221C);
  static const darkInk = Color(0xFFFFF4EA);
  static const darkInkSoft = Color(0xFFD8C8BB);
  static const darkLine = Color(0xFF3D322A);

  static const gradient = LinearGradient(
    colors: [orangeLight, orange, orangeDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Patient UI minimums from D6: body >= 22sp, headings >= 30sp, touch targets >= 64dp.
class PatientTokens {
  static const double bodyMin = 22;
  static const double headingMin = 30;
  static const double touchMin = 64;
  static const double talkButtonMin = 120;
}

const _fontFallback = ['NotoSansTamil'];

TextTheme _text(Color ink, Color soft, double scale) {
  TextStyle s(double size, FontWeight w, [Color? c]) => TextStyle(
        fontFamily: 'Nunito',
        fontFamilyFallback: _fontFallback,
        fontSize: size * scale,
        fontWeight: w,
        color: c ?? ink,
        height: 1.3,
      );
  return TextTheme(
    displayLarge: s(40, FontWeight.w800),
    displayMedium: s(34, FontWeight.w800),
    headlineLarge: s(30, FontWeight.w800),
    headlineMedium: s(26, FontWeight.w800),
    headlineSmall: s(22, FontWeight.w700),
    titleLarge: s(20, FontWeight.w700),
    titleMedium: s(17, FontWeight.w700),
    titleSmall: s(15, FontWeight.w700),
    bodyLarge: s(17, FontWeight.w400),
    bodyMedium: s(15, FontWeight.w400),
    bodySmall: s(13, FontWeight.w400, soft),
    labelLarge: s(15, FontWeight.w700),
    labelMedium: s(13, FontWeight.w600),
    labelSmall: s(12, FontWeight.w600, soft),
  );
}

ThemeData buildTheme({required Brightness brightness, double textScale = 1.0, bool patient = false}) {
  final dark = brightness == Brightness.dark;
  final ink = dark ? AppColors.darkInk : AppColors.ink;
  final soft = dark ? AppColors.darkInkSoft : AppColors.inkSoft;
  final bg = dark ? AppColors.darkBg : AppColors.cream;
  final card = dark ? AppColors.darkCard : AppColors.card;
  final line = dark ? AppColors.darkLine : AppColors.line;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.orange,
    brightness: brightness,
    primary: AppColors.orange,
    onPrimary: Colors.white,
    surface: card,
    onSurface: ink,
    error: AppColors.red,
  );
  final base = _text(ink, soft, patient ? 1.3 * textScale : textScale);
  final radius = BorderRadius.circular(patient ? 22 : 14);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    fontFamily: 'Nunito',
    fontFamilyFallback: _fontFallback,
    textTheme: base,
    dividerColor: line,
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: line)),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.titleLarge,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.orange,
        foregroundColor: Colors.white,
        minimumSize: Size(64, patient ? PatientTokens.touchMin : 44),
        textStyle: base.labelLarge,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(patient ? 20 : 12)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.orange,
        side: const BorderSide(color: AppColors.orange, width: 1.4),
        minimumSize: Size(64, patient ? PatientTokens.touchMin : 44),
        textStyle: base.labelLarge,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(patient ? 20 : 12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: AppColors.orange, textStyle: base.labelLarge),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? AppColors.darkBg : AppColors.peachSoft,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.orange, width: 1.6)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: base.bodyMedium?.copyWith(color: soft),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: dark ? AppColors.darkBg : AppColors.peachSoft,
      selectedColor: AppColors.peach,
      side: BorderSide(color: line),
      labelStyle: base.labelMedium,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.orange : (dark ? AppColors.darkLine : AppColors.line)),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: AppColors.orange,
      unselectedLabelColor: soft,
      indicatorColor: AppColors.orange,
      labelStyle: base.labelLarge,
      unselectedLabelStyle: base.labelLarge,
      dividerColor: line,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: base.bodyMedium?.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(backgroundColor: card, shape: RoundedRectangleBorder(borderRadius: radius)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, showDragHandle: true),
    navigationBarTheme: NavigationBarThemeData(
      height: 74,
      backgroundColor: card,
      elevation: 0,
      indicatorColor: AppColors.peach,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w700, fontSize: 12)),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            size: states.contains(WidgetState.selected) ? 27 : 25,
            color: states.contains(WidgetState.selected) ? AppColors.orangeDeep : soft,
          )),
    ),
  );
}

extension ThemeX on BuildContext {
  TextTheme get text => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get inkSoft => isDark ? AppColors.darkInkSoft : AppColors.inkSoft;
  Color get line => isDark ? AppColors.darkLine : AppColors.line;
  Color get cardColor => isDark ? AppColors.darkCard : AppColors.card;
  Color get tint => isDark ? AppColors.darkBg : AppColors.peachSoft;
  double get width => MediaQuery.sizeOf(this).width;
  bool get isWide => width >= 900;
}
