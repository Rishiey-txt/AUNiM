import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/util.dart';

/// OS-level notification scheduling (INV-07). Reminders are registered with the operating system from the persisted
/// local schedule, so they fire with the app closed, offline and after a restart (Android re-registers on boot via
/// the plugin's boot receiver). Instants are absolute UTC, so device time-zone changes cannot shift them.
class OsNotifications {
  OsNotifications._();
  static final instance = OsNotifications._();

  final plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  bool _ready = false;
  bool scheduleSupported = !kIsWeb;
  String? launchPayload;

  /// Payloads (occurrence ids, `lead:ID` or `inbox:ID`) of notifications the user tapped.
  Stream<String> get taps => _taps.stream;

  static const reminderChannel = AndroidNotificationDetails(
    'aunim_reminders',
    'Reminders',
    channelDescription: 'Medication, routine and event reminders',
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    fullScreenIntent: true,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    visibility: NotificationVisibility.public,
    ongoing: false,
    autoCancel: true,
  );
  static const gentleChannel = AndroidNotificationDetails(
    'aunim_heads_up',
    'Heads-up reminders',
    channelDescription: 'Lead-time reminders before an activity',
    importance: Importance.high,
    priority: Priority.high,
  );
  static const caregiverChannel = AndroidNotificationDetails(
    'aunim_caregiver_alerts',
    'Caregiver alerts',
    channelDescription: 'SOS and reminder alerts about the person you care for',
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
  );

  NotificationDetails details({bool fullScreen = true, bool caregiver = false}) => NotificationDetails(
        android: caregiver ? caregiverChannel : (fullScreen ? reminderChannel : gentleChannel),
        iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            interruptionLevel: fullScreen ? InterruptionLevel.timeSensitive : InterruptionLevel.active),
        macOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
      );

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
          requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      macOS: DarwinInitializationSettings(
          requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      linux: LinuxInitializationSettings(defaultActionName: 'Open AUNiM'),
      windows: WindowsInitializationSettings(
          appName: 'AUNiM', appUserModelId: 'Dev.Aunim.App', guid: '6c1a8f2e-3b7d-4c6e-9a51-2f0d7e4b8c13'),
      web: WebInitializationSettings(),
    );
    try {
      await plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (r) {
          if (r.payload != null) _taps.add(r.payload!);
        },
      );
      final launch = await plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) launchPayload = launch?.notificationResponse?.payload;
      _ready = true;
    } catch (e) {
      Log.info('notifications.init_failed', {'code': e.runtimeType.toString()});
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<bool> requestPermissions() async {
    if (!_ready) return false;
    try {
      if (kIsWeb) return true;
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          final ok = await _android?.requestNotificationsPermission() ?? false;
          if (!(await _android?.canScheduleExactNotifications() ?? true)) await _android?.requestExactAlarmsPermission();
          await _android?.requestFullScreenIntentPermission();
          return ok;
        case TargetPlatform.iOS:
          return await plugin
                  .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
                  ?.requestPermissions(alert: true, sound: true, badge: true) ??
              false;
        case TargetPlatform.macOS:
          return await plugin
                  .resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()
                  ?.requestPermissions(alert: true, sound: true, badge: true) ??
              false;
        default:
          return true;
      }
    } catch (_) {
      return false;
    }
  }

  /// Facts for the reminder-health panel (T2.10).
  Future<Map<String, Object?>> health() async {
    final out = <String, Object?>{};
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        out['notifications_permission'] = await _android?.areNotificationsEnabled();
        out['exact_alarm_permission'] = await _android?.canScheduleExactNotifications();
      }
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        final p = await plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.checkPermissions();
        out['notifications_permission'] = p?.isEnabled;
        out['platform_limit'] = 'ios_no_full_screen';
      }
      out['pending_os_notifications'] = scheduleSupported ? (await plugin.pendingNotificationRequests()).length : 0;
    } catch (_) {}
    if (!scheduleSupported) out['platform_limit'] = 'web_reminders_only_while_open';
    return out;
  }

  Future<bool> schedule({
    required int id,
    required DateTime utc,
    required String title,
    required String body,
    required String payload,
    bool fullScreen = true,
  }) async {
    if (!_ready || !scheduleSupported) return false;
    try {
      await plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(utc, tz.UTC),
        notificationDetails: details(fullScreen: fullScreen),
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        title: title,
        body: body,
        payload: payload,
      );
      return true;
    } on UnsupportedError {
      scheduleSupported = false;
      return false;
    } catch (e) {
      Log.info('notifications.schedule_failed', {'code': e.runtimeType.toString()});
      // Exact alarms not permitted: fall back to inexact so the reminder still arrives (health panel shows warning).
      try {
        await plugin.zonedSchedule(
          id: id,
          scheduledDate: tz.TZDateTime.from(utc, tz.UTC),
          notificationDetails: details(fullScreen: fullScreen),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: title,
          body: body,
          payload: payload,
        );
        return true;
      } catch (_) {
        return false;
      }
    }
  }

  Future<void> show(int id, String title, String body, {String? payload, bool caregiver = false}) async {
    if (!_ready) return;
    try {
      await plugin.show(
          id: id, title: title, body: body, payload: payload, notificationDetails: details(caregiver: caregiver));
    } catch (_) {}
  }

  Future<void> cancel(int id) async {
    if (!_ready) return;
    try {
      await plugin.cancel(id: id);
    } catch (_) {}
  }

  Future<Set<int>> pendingIds() async {
    if (!_ready || !scheduleSupported) return {};
    try {
      return (await plugin.pendingNotificationRequests()).map((p) => p.id).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Android only: notifications the OS has already posted (evidence a reminder fired while the app was closed).
  Future<Set<int>> activeIds() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return {};
    try {
      return (await _android?.getActiveNotifications() ?? []).map((a) => a.id ?? -1).toSet();
    } catch (_) {
      return {};
    }
  }
}
