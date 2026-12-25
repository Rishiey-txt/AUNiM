// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class L10nEn extends L10n {
  L10nEn([String locale = 'en']) : super(locale);

  @override
  String get appTagline => 'An AI Companion for Brighter Days';

  @override
  String get navHome => 'Home';

  @override
  String get navMemories => 'Memories';

  @override
  String get navToday => 'Today';

  @override
  String get sos => 'SOS';

  @override
  String greeting(String part, String name) {
    String _temp0 = intl.Intl.selectLogic(part, {
      'morning': 'Good morning',
      'afternoon': 'Good afternoon',
      'evening': 'Good evening',
      'other': 'Hello',
    });
    return '$_temp0, $name';
  }

  @override
  String weekdayPart(String weekday, String part) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'mon': 'Monday',
      'tue': 'Tuesday',
      'wed': 'Wednesday',
      'thu': 'Thursday',
      'fri': 'Friday',
      'sat': 'Saturday',
      'other': 'Sunday',
    });
    String _temp1 = intl.Intl.selectLogic(part, {
      'morning': 'morning',
      'afternoon': 'afternoon',
      'evening': 'evening',
      'other': 'night',
    });
    return '$_temp0 $_temp1';
  }

  @override
  String get talkToAunim => 'Talk to AUNiM';

  @override
  String get tapAndSpeak => 'Tap and speak';

  @override
  String get listening => 'Listening…';

  @override
  String get thinking => 'Thinking…';

  @override
  String get speaking => 'Speaking…';

  @override
  String get tapToStop => 'Tap to stop';

  @override
  String get offlineStatus =>
      'Offline — I can still show your memories and today\'s plan';

  @override
  String get offlineSpoken =>
      'I can\'t chat right now, but I can show your memories and today\'s plan.';

  @override
  String get nextReminder => 'Next reminder';

  @override
  String get viewAll => 'View all';

  @override
  String get nothingNext => 'Nothing else planned today';

  @override
  String get todaysPlan => 'Today\'s plan';

  @override
  String itemsLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count activities left',
      one: '1 activity left',
      zero: 'All done',
    );
    return '$_temp0';
  }

  @override
  String get viewPhotos => 'View photos';

  @override
  String get family => 'Family';

  @override
  String get talkToFamily => 'Talk to family';

  @override
  String get dailyRoutine => 'Daily routine';

  @override
  String get routineSub => 'Your day, step by step';

  @override
  String get photos => 'Photos';

  @override
  String get videos => 'Videos';

  @override
  String get voiceMemories => 'Voice memories';

  @override
  String get playVoice => 'Play voice';

  @override
  String get stop => 'Stop';

  @override
  String get talkAboutThis => 'Talk about this';

  @override
  String get previous => 'Previous';

  @override
  String get next => 'Next';

  @override
  String voiceMemoryFrom(String name) {
    return 'A voice memory from $name';
  }

  @override
  String recordedOn(String date) {
    return 'Recorded on $date';
  }

  @override
  String get noMemoriesYet => 'No memories yet. Your family can add them.';

  @override
  String get call => 'Call';

  @override
  String get noFamilyYet => 'No family members added yet.';

  @override
  String get reminderOk => 'OK';

  @override
  String get reminderLater => 'Later';

  @override
  String get didYouTakeIt => 'Did you take it?';

  @override
  String get yes => 'Yes';

  @override
  String get no => 'No';

  @override
  String get notSure => 'Not sure';

  @override
  String get reminderMedicine => 'Time for your medicine';

  @override
  String reminderRoutine(String title) {
    return 'Time for $title';
  }

  @override
  String reminderSoon(int minutes, String title) {
    return 'In $minutes minutes: $title';
  }

  @override
  String get markDone => 'Done';

  @override
  String get statusDone => 'Done';

  @override
  String get statusUpcoming => 'Upcoming';

  @override
  String get statusNow => 'Now';

  @override
  String get statusMissed => 'Missed';

  @override
  String get statusSnoozed => 'Later';

  @override
  String get statusTaken => 'Taken';

  @override
  String get statusNotTaken => 'Not taken';

  @override
  String get statusOk => 'Seen';

  @override
  String get sosHold => 'Hold to call for help';

  @override
  String get sosTapConfirm => 'Tap again to call for help';

  @override
  String get sosCalling => 'Calling for help';

  @override
  String get sosSaved => 'Saved on this device — sending…';

  @override
  String get sosSending => 'Sending…';

  @override
  String get sosSentWaiting => 'Sent. Waiting for your family to see it…';

  @override
  String sosSentTo(String names) {
    return 'Sent to $names';
  }

  @override
  String sosComing(String name) {
    return '$name has seen it and is responding';
  }

  @override
  String get sosNoNetwork => 'No network — will keep trying';

  @override
  String get sosFailed => 'Could not reach anyone yet — still trying';

  @override
  String get sosNoCaregivers =>
      'No caregiver is linked yet. Please call someone nearby.';

  @override
  String get close => 'Close';

  @override
  String get settings => 'Settings';

  @override
  String get enterPin => 'Caregiver PIN';

  @override
  String get wrongPin => 'That PIN is not right';

  @override
  String get pairTitle => 'Connect this device';

  @override
  String get pairBody =>
      'Ask your caregiver for the 8-digit pairing code from their AUNiM app.';

  @override
  String get pairButton => 'Connect';

  @override
  String get pairingCode => 'Pairing code';

  @override
  String get deviceRevoked => 'This device was disconnected by your caregiver.';

  @override
  String get micPermission => 'Please allow the microphone so I can hear you.';

  @override
  String get sayAgain => 'Say again';

  @override
  String get youSaid => 'You';

  @override
  String nextAt(String title, String time) {
    return 'Next: $title at $time';
  }

  @override
  String get language => 'Companion language';

  @override
  String get voiceSpeed => 'Voice speed';

  @override
  String get slow => 'Slow';

  @override
  String get normal => 'Normal';

  @override
  String get textSize => 'Text size';

  @override
  String get large => 'Large';

  @override
  String get extraLarge => 'Extra large';

  @override
  String get theme => 'Theme';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get reminderHealth => 'Reminder health';

  @override
  String get help => 'Help';

  @override
  String get disconnectDevice => 'Disconnect this device';

  @override
  String get nothingToday => 'Nothing is planned for today.';

  @override
  String get requestSent => 'Your family has been told.';
}
