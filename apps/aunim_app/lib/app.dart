import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/api.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/widgets/brand.dart';
import 'features/auth/login_page.dart';
import 'features/caregiver/shell.dart';
import 'features/onboarding/connect_page.dart';
import 'features/onboarding/landing_page.dart';
import 'features/onboarding/launch_language_page.dart';
import 'features/onboarding/role_page.dart';
import 'features/patient/memory_view_page.dart';
import 'features/patient/pairing_page.dart';
import 'features/patient/reminder_page.dart';
import 'features/patient/shell.dart';
import 'features/patient/sos_page.dart';
import 'features/patient/talk_page.dart';
import 'l10n/app_localizations.dart';
import 'services/audio.dart';
import 'services/caregiver_inbox.dart';
import 'services/device_service.dart';
import 'services/notifications.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

class _RouterRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final _refresh = _RouterRefresh();

final routerProvider = Provider<GoRouter>((ref) {
  ref.listen(sessionProvider, (_, _) => _refresh.ping());
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    refreshListenable: _refresh,
    initialLocation: '/',
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      if (!s.ready) {
        return state.matchedLocation == '/splash' ? null : '/splash';
      }
      final loc = state.matchedLocation;
      if (s.uiLocale == null) return loc == '/lang' ? null : '/lang';
      if (s.aiConfiguredKnown && !s.aiConfigured) {
        return loc == '/connect' ? null : '/connect';
      }
      const open = {'/', '/role', '/login', '/pair', '/lang', '/connect'};
      switch (s.mode) {
        case AppMode.none:
          return open.contains(loc) ? null : '/';
        case AppMode.caregiver:
          return loc.startsWith('/c/') ? null : '/c/dashboard';
        case AppMode.patient:
          return loc.startsWith('/p/') ? null : '/p/home';
      }
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const _Splash()),
      GoRoute(path: '/lang', builder: (_, _) => const LaunchLanguagePage()),
      GoRoute(path: '/connect', builder: (_, _) => const ConnectPage()),
      GoRoute(path: '/', builder: (_, _) => const LandingPage()),
      GoRoute(path: '/role', builder: (_, _) => const RolePage()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/pair', builder: (_, _) => const PairingPage()),
      GoRoute(
        path: '/c/:section',
        builder: (_, st) =>
            CaregiverShell(section: st.pathParameters['section']!),
      ),
      GoRoute(
        path: '/p/memory/:id',
        builder: (_, st) => MemoryViewPage(
          memoryId: st.pathParameters['id']!,
          autoplay: st.uri.queryParameters['play'] == '1',
        ),
      ),
      GoRoute(
        path: '/p/reminder/:id',
        builder: (_, st) =>
            ReminderPage(occurrenceId: st.pathParameters['id']!),
      ),
      GoRoute(
        path: '/p/talk-about/:id',
        builder: (_, st) => TalkPage(memoryId: st.pathParameters['id']),
      ),
      GoRoute(
        path: '/p/reminder-talk/:id',
        builder: (_, st) => TalkPage(
          occurrenceId: st.pathParameters['id'],
          reminderStage: st.uri.queryParameters['stage'],
        ),
      ),
      GoRoute(
        path: '/p/sos',
        builder: (_, st) =>
            SosPage(autoStart: st.uri.queryParameters['start'] == '1'),
      ),
      GoRoute(
        path: '/p/:section',
        builder: (_, st) =>
            PatientShell(section: st.pathParameters['section']!),
      ),
    ],
  );
});

class AunimApp extends ConsumerStatefulWidget {
  const AunimApp({super.key});

  @override
  ConsumerState<AunimApp> createState() => _AunimAppState();
}

class _AunimAppState extends ConsumerState<AunimApp>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _due;
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Api.instance.onCaregiverSignedOut = () =>
        ref.read(sessionProvider.notifier).signOutCaregiver();
    Api.instance.onDeviceRevoked = () async {
      await DeviceService.instance.wipe();
      await ref.read(sessionProvider.notifier).deviceUnpaired(revoked: true);
    };
    _due = DeviceService.instance.dueReminders.listen(_openReminder);
    _taps = OsNotifications.instance.taps.listen(_onTap);
    final restore = ref.read(sessionProvider.notifier).restore();
    final notificationsReady = OsNotifications.instance.init();
    unawaited(AudioService.instance.init());
    Future.wait<void>([restore, notificationsReady])
        .then((_) => _onModeChanged(ref.read(sessionProvider).mode));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _due?.cancel();
    _taps?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ref.read(sessionProvider).mode == AppMode.patient) {
      DeviceService.instance.recover().then(
        (_) => DeviceService.instance.sync(),
      );
    }
  }

  void _onModeChanged(AppMode mode) {
    if (mode == AppMode.patient) {
      DeviceService.instance.start();
      final p = OsNotifications.instance.launchPayload;
      if (p != null) {
        OsNotifications.instance.launchPayload = null;
        Future.delayed(const Duration(milliseconds: 600), () => _onTap(p));
      }
    } else {
      DeviceService.instance.stop();
    }
    if (mode == AppMode.caregiver) {
      CaregiverInbox.instance.start();
    } else {
      CaregiverInbox.instance.stop();
    }
  }

  void _openReminder(String occurrenceId) {
    final r = ref.read(routerProvider);
    if (DeviceService.instance.showingReminder == occurrenceId) return;
    r.push('/p/reminder/$occurrenceId');
  }

  void _onTap(String payload) {
    final mode = ref.read(sessionProvider).mode;
    final r = ref.read(routerProvider);
    if (mode == AppMode.patient && !payload.contains(':')) {
      _openReminder(payload);
    } else if (mode == AppMode.caregiver && payload.startsWith('inbox:')) {
      r.go('/c/alerts');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((s) => s.mode), (prev, next) {
      if (prev != next) _onModeChanged(next);
    });
    final s = ref.watch(sessionProvider);
    final router = ref.watch(routerProvider);
    final patient = s.mode == AppMode.patient;
    return MaterialApp.router(
      title: 'AUNiM',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: buildTheme(
        brightness: Brightness.light,
        textScale: patient ? s.textScale : 1.0,
        patient: patient,
      ),
      darkTheme: buildTheme(
        brightness: Brightness.dark,
        textScale: patient ? s.textScale : 1.0,
        patient: patient,
      ),
      themeMode: patient ? s.themeMode : s.caregiverThemeMode,
      // Screen text follows the launch-screen Tamil/English choice; ta-Latn (Thanglish) stays voice-only.
      locale: s.uiLocale ?? const Locale('en'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: (locale, supported) {
        if (locale == null) return const Locale('en');
        for (final l in supported) {
          if (l.languageCode == locale.languageCode &&
              l.scriptCode == locale.scriptCode) {
            return l;
          }
        }
        return supported.firstWhere(
          (l) => l.languageCode == locale.languageCode,
          orElse: () => const Locale('en'),
        );
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: AunimLogo(size: 72)));
}
