import 'package:aunim/core/theme.dart';
import 'package:aunim/core/session.dart';
import 'package:aunim/features/caregiver/providers.dart';
import 'package:aunim/features/caregiver/settings_page.dart';
import 'package:aunim/features/patient/settings_page.dart';
import 'package:aunim/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child, {Locale locale = const Locale('en')}) =>
    ProviderScope(
      child: MaterialApp(
        theme: buildTheme(brightness: Brightness.light, patient: true),
        locale: locale,
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: child),
      ),
    );

void main() {
  test('patient theme meets D6 accessibility tokens', () {
    final theme = buildTheme(brightness: Brightness.light, patient: true);
    expect(
      theme.textTheme.bodyLarge!.fontSize,
      greaterThanOrEqualTo(PatientTokens.bodyMin),
    );
    expect(
      theme.textTheme.headlineLarge!.fontSize,
      greaterThanOrEqualTo(PatientTokens.headingMin),
    );
    expect(
      theme.textTheme.bodyLarge!.fontSize,
      lessThanOrEqualTo(PatientTokens.bodyMin + 1),
    );
    expect(
      theme.textTheme.headlineLarge!.fontSize,
      lessThanOrEqualTo(PatientTokens.headingMin + 1),
    );
    final extraLargeTheme = buildTheme(
      brightness: Brightness.light,
      textScale: 1.2,
      patient: true,
    );
    expect(
      extraLargeTheme.textTheme.bodyLarge!.fontSize,
      closeTo(PatientTokens.bodyMin * 1.2, 0.01),
    );
    expect(
      extraLargeTheme.textTheme.headlineLarge!.fontSize,
      closeTo(PatientTokens.headingMin * 1.2, 0.01),
    );
    final minSize = theme.filledButtonTheme.style!.minimumSize!.resolve({})!;
    expect(minSize.height, greaterThanOrEqualTo(PatientTokens.touchMin));
    final outlined = theme.outlinedButtonTheme.style!.minimumSize!.resolve({})!;
    expect(outlined.height, greaterThanOrEqualTo(PatientTokens.touchMin));
  });

  test('caregiver theme toggle updates and persists light/dark mode', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(sessionProvider.notifier);
    await controller.setCaregiverThemeMode(ThemeMode.dark);
    expect(container.read(sessionProvider).caregiverThemeMode, ThemeMode.dark);

    await controller.setCaregiverThemeMode(ThemeMode.light);
    expect(container.read(sessionProvider).caregiverThemeMode, ThemeMode.light);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('caregiver_theme'), ThemeMode.light.name);
  });

  testWidgets('caregiver Settings switch changes the app to dark mode', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        currentPatientProvider.overrideWith((ref) async => null),
        apiGet('/v1/conversation/status').overrideWith(
          (ref) async => {
            'models': {'llm': 'LLM', 'stt': 'STT', 'tts': 'TTS'},
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(brightness: Brightness.light),
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: const [
            L10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const Scaffold(body: CaregiverSettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.byType(Switch);
    expect(toggle, findsOneWidget);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(container.read(sessionProvider).caregiverThemeMode, ThemeMode.dark);
  });

  testWidgets('all patient strings exist in ta, en and ta-Latn', (
    tester,
  ) async {
    for (final locale in const [
      Locale('en'),
      Locale('ta'),
      Locale.fromSubtags(languageCode: 'ta', scriptCode: 'Latn'),
    ]) {
      late L10n t;
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (c) {
              t = L10n.of(c);
              return const SizedBox();
            },
          ),
          locale: locale,
        ),
      );
      expect(t.talkToAunim, isNotEmpty);
      expect(t.reminderOk, isNotEmpty);
      expect(t.notSure, isNotEmpty);
      expect(t.memoryPlaceholder, isNotEmpty);
      expect(t.recordedOn('26 Dec 2026'), isNotEmpty);
      expect(t.greeting('morning', 'Amma'), contains('Amma'));
    }
    expect(L10n.supportedLocales.length, 3);
  });

  testWidgets('Thanglish locale resolves to romanised strings', (tester) async {
    late L10n t;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (c) {
            t = L10n.of(c);
            return const SizedBox();
          },
        ),
        locale: const Locale.fromSubtags(
          languageCode: 'ta',
          scriptCode: 'Latn',
        ),
      ),
    );
    expect(t.reminderLater, 'Konjam aprom');
    expect(RegExp(r'[஀-௿]').hasMatch(t.talkToAunim), isFalse);
  });

  testWidgets('patient settings are not reachable without the caregiver PIN', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const PatientSettingsPage()));
    await tester.pump();
    expect(find.text('Caregiver PIN'), findsOneWidget);
    expect(find.text('Language'), findsNothing);
    expect(find.text('Disconnect this device'), findsNothing);
  });
}
