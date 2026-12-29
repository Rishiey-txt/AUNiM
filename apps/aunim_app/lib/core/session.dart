import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'util.dart';

enum AppMode { none, caregiver, patient }

@immutable
class SessionState {
  const SessionState({
    this.mode = AppMode.none,
    this.caregiver,
    this.patientId,
    this.devicePatientId,
    this.devicePatientName,
    this.patientLocale = const Locale('ta', 'Latn'),
    this.uiLocale = const Locale('en'),
    this.aiConfigured = false,
    this.aiConfiguredKnown = false,
    this.textScale = 1.0,
    this.themeMode = ThemeMode.light,
    this.caregiverThemeMode = ThemeMode.light,
    this.revokedNotice = false,
    this.ready = false,
  });

  final AppMode mode;
  final Json? caregiver;
  final String? patientId; // caregiver's selected patient
  final String? devicePatientId; // paired device's patient
  final String? devicePatientName;
  final Locale patientLocale;
  final Locale uiLocale; // Interface language, configurable in settings.
  final bool aiConfigured; // whether the app has a working Sarvam API key, set from the connect screen
  final bool aiConfiguredKnown;
  final double textScale;
  final ThemeMode themeMode;
  final ThemeMode caregiverThemeMode;
  final bool revokedNotice;
  final bool ready;

  SessionState copyWith({
    AppMode? mode,
    Json? caregiver,
    bool clearCaregiver = false,
    String? patientId,
    bool clearPatient = false,
    String? devicePatientId,
    String? devicePatientName,
    bool clearDevice = false,
    Locale? patientLocale,
    Locale? uiLocale,
    bool? aiConfigured,
    bool? aiConfiguredKnown,
    double? textScale,
    ThemeMode? themeMode,
    ThemeMode? caregiverThemeMode,
    bool? revokedNotice,
    bool? ready,
  }) => SessionState(
    mode: mode ?? this.mode,
    caregiver: clearCaregiver ? null : (caregiver ?? this.caregiver),
    patientId: clearPatient ? null : (patientId ?? this.patientId),
    devicePatientId: clearDevice
        ? null
        : (devicePatientId ?? this.devicePatientId),
    devicePatientName: clearDevice
        ? null
        : (devicePatientName ?? this.devicePatientName),
    patientLocale: patientLocale ?? this.patientLocale,
    uiLocale: uiLocale ?? this.uiLocale,
    aiConfigured: aiConfigured ?? this.aiConfigured,
    aiConfiguredKnown: aiConfiguredKnown ?? this.aiConfiguredKnown,
    textScale: textScale ?? this.textScale,
    themeMode: themeMode ?? this.themeMode,
    caregiverThemeMode: caregiverThemeMode ?? this.caregiverThemeMode,
    revokedNotice: revokedNotice ?? this.revokedNotice,
    ready: ready ?? this.ready,
  );
}

Locale localeFor(String lang) => lang == 'ta-Latn'
    ? const Locale.fromSubtags(languageCode: 'ta', scriptCode: 'Latn')
    : Locale(lang);

String langCode(Locale l) => l.languageCode == 'ta' && l.scriptCode == 'Latn'
    ? 'ta-Latn'
    : l.languageCode;

class SessionController extends Notifier<SessionState> {
  @override
  SessionState build() => const SessionState();

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    await Api.instance.load();
    final modeName = prefs.getString('mode');
    var mode = AppMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => AppMode.none,
    );
    if (mode == AppMode.caregiver && !Api.instance.hasCaregiver) {
      mode = AppMode.none;
    }
    if (mode == AppMode.patient && !Api.instance.hasDevice) mode = AppMode.none;
    final uiLangCode = prefs.getString('ui_lang');
    // A cached server configuration avoids startup network work; a fresh install checks in the background.
    final aiConfigured = prefs.getBool('ai_configured_cached') == true;
    state = state.copyWith(
      mode: mode,
      patientId: prefs.getString('cg_patient'),
      devicePatientId: prefs.getString('device_patient'),
      devicePatientName: prefs.getString('device_patient_name'),
      patientLocale: localeFor(
        prefs.getString('patient_lang') == 'ta-Latn'
            ? 'ta'
            : prefs.getString('patient_lang') ?? 'ta',
      ),
      uiLocale: Locale(uiLangCode ?? 'en'),
      aiConfigured: aiConfigured,
      aiConfiguredKnown: aiConfigured,
      textScale: prefs.getDouble('patient_text_scale') ?? 1.0,
      themeMode: ThemeMode.values.firstWhere(
        (mode) => mode.name == prefs.getString('patient_theme'),
        orElse: () => prefs.getBool('patient_dark') == true
            ? ThemeMode.dark
            : ThemeMode.system,
      ),
      caregiverThemeMode: ThemeMode.values.firstWhere(
        (mode) => mode.name == prefs.getString('caregiver_theme'),
        orElse: () => ThemeMode.system,
      ),
      ready: true,
    );
    if (!aiConfigured) unawaited(_checkAiConfiguration(prefs));
    if (mode == AppMode.caregiver) {
      unawaited(_restoreCaregiver());
    }
  }

  Future<void> _checkAiConfiguration(SharedPreferences prefs) async {
    try {
      final response = await Api.instance
          .get('/v1/system/status')
          .timeout(const Duration(seconds: 3));
      final configuredValue = response is Json
          ? response['ai_configured']
          : null;
      if (configuredValue is! bool) {
        Log.info('session.ai_status_invalid', {'code': 'invalid_response'});
        return;
      }

      state = state.copyWith(
        aiConfigured: configuredValue,
        aiConfiguredKnown: true,
      );
      if (configuredValue) {
        try {
          await prefs.setBool('ai_configured_cached', true);
        } on Exception catch (e) {
          Log.info('session.ai_status_cache_failed', {
            'code': e.runtimeType.toString(),
          });
        }
      }
    } on TimeoutException {
      Log.info('session.ai_status_timeout', {'code': 'timeout'});
    } on ApiError catch (e) {
      Log.info('session.ai_status_unavailable', {'code': e.code});
    }
  }

  Future<void> _restoreCaregiver() async {
    try {
      state = state.copyWith(
        caregiver: await Api.instance.get('/v1/auth/me') as Json,
      );
    } on ApiError catch (e) {
      if (e.isAuth) {
        await signOutCaregiver();
      } else {
        Log.info('session.caregiver_restore_failed', {'code': e.code});
      }
    }
  }

  Future<void> _saveMode(AppMode m) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mode', m.name);
  }

  Future<void> caregiverSignedIn(Json auth) async {
    await Api.instance.setCaregiverTokens(
      auth['access_token'] as String,
      auth['refresh_token'] as String,
    );
    await _saveMode(AppMode.caregiver);
    state = state.copyWith(
      mode: AppMode.caregiver,
      caregiver: auth['caregiver'] as Json,
    );
  }

  Future<void> selectPatient(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove('cg_patient');
      state = state.copyWith(clearPatient: true);
    } else {
      await prefs.setString('cg_patient', id);
      state = state.copyWith(patientId: id);
    }
  }

  void setCaregiver(Json me) => state = state.copyWith(caregiver: me);

  Future<void> signOutCaregiver() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('mode');
    await prefs.remove('cg_patient');
    await Api.instance.setCaregiverTokens(null, null);
    state = state.copyWith(
      mode: AppMode.none,
      clearCaregiver: true,
      clearPatient: true,
    );
  }

  Future<void> devicePaired(Json pair) async {
    await Api.instance.setDeviceToken(pair['device_token'] as String);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('device_patient', pair['patient_id'] as String);
    await prefs.setString(
      'device_patient_name',
      pair['patient_display_name'] as String,
    );
    await _saveMode(AppMode.patient);
    state = state.copyWith(
      mode: AppMode.patient,
      devicePatientId: pair['patient_id'] as String,
      devicePatientName: pair['patient_display_name'] as String,
      revokedNotice: false,
    );
  }

  Future<void> deviceUnpaired({bool revoked = false}) async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in ['mode', 'device_patient', 'device_patient_name']) {
      await prefs.remove(k);
    }
    await Api.instance.setDeviceToken(null);
    state = state.copyWith(
      mode: AppMode.none,
      clearDevice: true,
      revokedNotice: revoked,
    );
  }

  Future<void> setPatientPrefs({
    String? lang,
    double? textScale,
    ThemeMode? themeMode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (lang != null) await prefs.setString('patient_lang', lang);
    if (textScale != null) {
      await prefs.setDouble('patient_text_scale', textScale);
    }
    if (themeMode != null) {
      await prefs.setString('patient_theme', themeMode.name);
    }
    state = state.copyWith(
      patientLocale: lang != null ? localeFor(lang) : null,
      textScale: textScale,
      themeMode: themeMode,
    );
  }

  Future<void> setCaregiverThemeMode(ThemeMode themeMode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('caregiver_theme', themeMode.name);
    state = state.copyWith(caregiverThemeMode: themeMode);
  }

  Future<void> setUiLocale(Locale locale) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ui_lang', locale.languageCode);
    state = state.copyWith(uiLocale: locale);
  }

  Future<void> setAiConfigured() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ai_configured_cached', true);
    state = state.copyWith(aiConfigured: true, aiConfiguredKnown: true);
  }

  Future<void> leaveToRoleSelect() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('mode');
    state = state.copyWith(mode: AppMode.none);
  }

  void clearRevokedNotice() => state = state.copyWith(revokedNotice: false);
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);
