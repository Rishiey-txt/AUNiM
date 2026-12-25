import 'package:flutter/material.dart';

/// Black and orange palette: near-black ink/surfaces with a warm orange gradient accent.
class AppColors {
  static const orange = Color(0xFFFF6A1A);
  static const orangeDeep = Color(0xFFB33A00);
  static const orangeLight = Color(0xFFFFA24D);
  static const peach = Color(0xFFFFE3CC);
  static const peachSoft = Color(0xFFFFF1E4);
  static const cream = Color(0xFFF7F6F4);
  static const creamDeep = Color(0xFFF0E9E2);
  static const card = Colors.white;
  static const ink = Color(0xFF131313);
  static const inkSoft = Color(0xFF6B6560);
  static const line = Color(0xFFE9E3DC);
  // Only 4 colours in the whole app: black (ink), white (card/cream), orange
  // (the one accent) and red (reserved only for danger/SOS). Every status hue
  // below is an alias onto that set, so a screen that asks for "green" or
  // "blue" still renders in the 4-colour system.
  static const green = orange;
  static const greenSoft = peachSoft;
  static const red = Color(0xFFE0453A);
  static const redSoft = Color(0xFFFDE7E5);
  static const amber = orange;
  static const amberSoft = peachSoft;
  static const blue = orange;
  static const blueSoft = peachSoft;
  static const purple = orange;
  static const purpleSoft = peachSoft;

  // Dark mode (caregiver-selectable for patients, D6 contrast >= 7:1 on primary text).
  static const darkBg = Color(0xFF0A0A0A);
  static const darkCard = Color(0xFF1A1A1A);
  static const darkInk = Color(0xFFF7F3EF);
  static const darkInkSoft = Color(0xFFC9C2BA);
  static const darkLine = Color(0xFF2E2A26);

  /// Warm orange gradient: used for the mic button, avatar and glass accents.
  static const gradient = LinearGradient(
    colors: [orangeLight, orange, orangeDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const darkTint = Color(0xFF3A2410);
  static const darkTintSoft = Color(0xFF26190C);

  /// Soft, low-contrast shadow shared by cards and floating controls.
  static List<BoxShadow> softShadow(bool dark) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: dark ? 0.35 : 0.06),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];
}

/// Patient UI minimums from D6: body >= 22sp, headings >= 30sp, touch targets >= 64dp.
class PatientTokens {
  static const double bodyMin = 22;
  static const double headingMin = 30;
  static const double headerTitle = 30;
  static const double headerSubtitle = 17;
  static const double touchMin = 64;
  static const double talkButtonMin = 120;
}

const _fontFallback = ['NotoSansTamil'];

TextTheme _text(Color ink, Color soft, double scale, {bool patient = false}) {
  double f(double regular, double patientSize) =>
      patient ? patientSize : regular;
  TextStyle s(double size, FontWeight w, [Color? c]) => TextStyle(
    fontFamily: 'Nunito',
    fontFamilyFallback: _fontFallback,
    fontSize: size * scale,
    fontWeight: w,
    color: c ?? ink,
    height: 1.3,
  );
  return TextTheme(
    displayLarge: s(f(40, 40), FontWeight.w800),
    displayMedium: s(f(34, 34), FontWeight.w800),
    headlineLarge: s(f(30, PatientTokens.headingMin), FontWeight.w800),
    headlineMedium: s(f(26, PatientTokens.headingMin), FontWeight.w800),
    headlineSmall: s(f(22, PatientTokens.headingMin), FontWeight.w700),
    titleLarge: s(f(20, PatientTokens.bodyMin), FontWeight.w700),
    titleMedium: s(f(17, PatientTokens.bodyMin), FontWeight.w700),
    titleSmall: s(f(15, 20), FontWeight.w700),
    bodyLarge: s(f(17, PatientTokens.bodyMin), FontWeight.w400),
    bodyMedium: s(f(15, 20), FontWeight.w400),
    bodySmall: s(f(13, 17), FontWeight.w400, soft),
    labelLarge: s(f(15, 20), FontWeight.w700),
    labelMedium: s(f(13, 17), FontWeight.w600),
    labelSmall: s(f(12, 16), FontWeight.w600, soft),
  );
}

ThemeData buildTheme({
  required Brightness brightness,
  double textScale = 1.0,
  bool patient = false,
}) {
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
  final base = _text(ink, soft, textScale, patient: patient);
  final radius = BorderRadius.circular(patient ? 28 : 20);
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: line.withValues(alpha: 0.6)),
      ),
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(patient ? 20 : 16),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: dark ? AppColors.orangeLight : AppColors.orange,
        side: BorderSide(
          color: dark ? AppColors.orangeLight : AppColors.orange,
          width: 1.4,
        ),
        minimumSize: Size(64, patient ? PatientTokens.touchMin : 44),
        textStyle: base.labelLarge,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(patient ? 20 : 16),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: dark ? AppColors.orangeLight : AppColors.orange,
        textStyle: base.labelLarge,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? AppColors.darkTintSoft : Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.orange, width: 1.6),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: base.bodyMedium?.copyWith(color: soft),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: dark ? AppColors.darkTintSoft : Colors.white,
      selectedColor: dark ? AppColors.darkTint : AppColors.peach,
      side: BorderSide(color: line),
      labelStyle: base.labelMedium,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.orange
            : (dark ? AppColors.darkLine : AppColors.line),
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: dark ? AppColors.orangeLight : AppColors.orange,
      unselectedLabelColor: soft,
      indicatorColor: dark ? AppColors.orangeLight : AppColors.orange,
      labelStyle: base.labelLarge,
      unselectedLabelStyle: base.labelLarge,
      dividerColor: line,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? AppColors.darkTint : AppColors.ink,
      contentTextStyle: base.bodyMedium?.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      showDragHandle: true,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 74,
      backgroundColor: card,
      elevation: 0,
      indicatorColor: dark ? AppColors.darkTint : AppColors.peach,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Nunito',
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: states.contains(WidgetState.selected) ? 27 : 25,
          color: states.contains(WidgetState.selected)
              ? (dark ? AppColors.orangeLight : AppColors.orangeDeep)
              : soft,
        ),
      ),
    ),
  );
}

extension ThemeX on BuildContext {
  TextTheme get text => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get inkSoft => isDark ? AppColors.darkInkSoft : AppColors.inkSoft;
  Color get line => isDark ? AppColors.darkLine : AppColors.line;
  Color get cardColor => isDark ? AppColors.darkCard : AppColors.card;
  Color get tint => isDark ? AppColors.darkTintSoft : AppColors.peachSoft;
  Color get tintStrong => isDark ? AppColors.darkTint : AppColors.peach;
  Color get bg => Theme.of(this).scaffoldBackgroundColor;
  Color get accentText => isDark ? AppColors.orangeLight : AppColors.orangeDeep;
  double get width => MediaQuery.sizeOf(this).width;
  bool get isWide => width >= 900;
}
