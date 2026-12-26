import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ta.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of L10n
/// returned by `L10n.of(context)`.
///
/// Applications need to include `L10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: L10n.localizationsDelegates,
///   supportedLocales: L10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the L10n.supportedLocales
/// property.
abstract class L10n {
  L10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static L10n of(BuildContext context) {
    return Localizations.of<L10n>(context, L10n)!;
  }

  static const LocalizationsDelegate<L10n> delegate = _L10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ta'),
    Locale.fromSubtags(languageCode: 'ta', scriptCode: 'Latn'),
  ];

  /// No description provided for @connectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect AUNiM'**
  String get connectTitle;

  /// No description provided for @connectSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the API key your family set up for this AUNiM server.'**
  String get connectSubtitle;

  /// No description provided for @connectHint.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get connectHint;

  /// No description provided for @connectButton.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connectButton;

  /// No description provided for @connectServerLink.
  ///
  /// In en, this message translates to:
  /// **'Server address'**
  String get connectServerLink;

  /// No description provided for @connectDontHaveKey.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have a key? Ask whoever set up this AUNiM server.'**
  String get connectDontHaveKey;

  /// No description provided for @connectError.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t work. Check the key and try again.'**
  String get connectError;

  /// No description provided for @landingHeroLine1.
  ///
  /// In en, this message translates to:
  /// **'A familiar voice,'**
  String get landingHeroLine1;

  /// No description provided for @landingHeroLine2.
  ///
  /// In en, this message translates to:
  /// **'close at hand'**
  String get landingHeroLine2;

  /// No description provided for @landingHeroBody.
  ///
  /// In en, this message translates to:
  /// **'Talk, hear what comes next, and stay close to family.'**
  String get landingHeroBody;

  /// No description provided for @landingGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get landingGetStarted;

  /// No description provided for @landingLearnMore.
  ///
  /// In en, this message translates to:
  /// **'Learn More'**
  String get landingLearnMore;

  /// No description provided for @landingVoiceLanguages.
  ///
  /// In en, this message translates to:
  /// **'Voice in 10 Indian languages and English, including code-mixing'**
  String get landingVoiceLanguages;

  /// No description provided for @landingNavVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get landingNavVoice;

  /// No description provided for @landingNavMemories.
  ///
  /// In en, this message translates to:
  /// **'Memories'**
  String get landingNavMemories;

  /// No description provided for @landingNavReminders.
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get landingNavReminders;

  /// No description provided for @landingNavCare.
  ///
  /// In en, this message translates to:
  /// **'Care'**
  String get landingNavCare;

  /// No description provided for @landingRevokedNotice.
  ///
  /// In en, this message translates to:
  /// **'This device was disconnected by a caregiver. Its local patient data has been erased.'**
  String get landingRevokedNotice;

  /// No description provided for @landingOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get landingOk;

  /// No description provided for @landingAboutTitle.
  ///
  /// In en, this message translates to:
  /// **'What AUNiM does'**
  String get landingAboutTitle;

  /// No description provided for @landingAboutVoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Talks in 10 Indian languages and English'**
  String get landingAboutVoiceTitle;

  /// No description provided for @landingAboutVoiceBody.
  ///
  /// In en, this message translates to:
  /// **'Answers only from information your family has recorded — it says \"I don\'t know\" instead of guessing.'**
  String get landingAboutVoiceBody;

  /// No description provided for @landingAboutRemindersTitle.
  ///
  /// In en, this message translates to:
  /// **'Reminders that really ring'**
  String get landingAboutRemindersTitle;

  /// No description provided for @landingAboutRemindersBody.
  ///
  /// In en, this message translates to:
  /// **'Scheduled on the device itself, so they work with the app closed, offline and after a restart.'**
  String get landingAboutRemindersBody;

  /// No description provided for @landingAboutMemoriesTitle.
  ///
  /// In en, this message translates to:
  /// **'Family memories'**
  String get landingAboutMemoriesTitle;

  /// No description provided for @landingAboutMemoriesBody.
  ///
  /// In en, this message translates to:
  /// **'Photos, stories and recorded voices, curated by caregivers and available offline.'**
  String get landingAboutMemoriesBody;

  /// No description provided for @landingAboutSosTitle.
  ///
  /// In en, this message translates to:
  /// **'Honest SOS'**
  String get landingAboutSosTitle;

  /// No description provided for @landingAboutSosBody.
  ///
  /// In en, this message translates to:
  /// **'Shows \"sent\" only when a caregiver\'s phone has actually received it.'**
  String get landingAboutSosBody;

  /// No description provided for @landingAboutDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'AUNiM is a companion and care-coordination tool. It does not diagnose or give medical advice.'**
  String get landingAboutDisclaimer;

  /// No description provided for @serverSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'AUNiM server'**
  String get serverSheetTitle;

  /// No description provided for @serverSheetBody.
  ///
  /// In en, this message translates to:
  /// **'Phones and tablets on the same Wi-Fi use the computer\'s address, e.g. http://192.168.1.20:8000'**
  String get serverSheetBody;

  /// No description provided for @serverSheetLabel.
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get serverSheetLabel;

  /// No description provided for @serverSheetReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get serverSheetReset;

  /// No description provided for @serverSheetSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get serverSheetSave;

  /// No description provided for @appTagline.
  ///
  /// In en, this message translates to:
  /// **'An AI Companion for Brighter Days'**
  String get appTagline;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navMemories.
  ///
  /// In en, this message translates to:
  /// **'Memories'**
  String get navMemories;

  /// No description provided for @navToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get navToday;

  /// No description provided for @sos.
  ///
  /// In en, this message translates to:
  /// **'SOS'**
  String get sos;

  /// No description provided for @greeting.
  ///
  /// In en, this message translates to:
  /// **'{part, select, morning{Good morning} afternoon{Good afternoon} evening{Good evening} other{Hello}}, {name}'**
  String greeting(String part, String name);

  /// No description provided for @weekdayPart.
  ///
  /// In en, this message translates to:
  /// **'{weekday, select, mon{Monday} tue{Tuesday} wed{Wednesday} thu{Thursday} fri{Friday} sat{Saturday} other{Sunday}} {part, select, morning{morning} afternoon{afternoon} evening{evening} other{night}}'**
  String weekdayPart(String weekday, String part);

  /// No description provided for @talkToAunim.
  ///
  /// In en, this message translates to:
  /// **'Talk to AUNiM'**
  String get talkToAunim;

  /// No description provided for @tapAndSpeak.
  ///
  /// In en, this message translates to:
  /// **'Tap and speak'**
  String get tapAndSpeak;

  /// No description provided for @listening.
  ///
  /// In en, this message translates to:
  /// **'Listening…'**
  String get listening;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get thinking;

  /// No description provided for @speaking.
  ///
  /// In en, this message translates to:
  /// **'Speaking…'**
  String get speaking;

  /// No description provided for @tapToStop.
  ///
  /// In en, this message translates to:
  /// **'Tap to stop'**
  String get tapToStop;

  /// No description provided for @offlineStatus.
  ///
  /// In en, this message translates to:
  /// **'Offline — I can still show your memories and today\'s plan'**
  String get offlineStatus;

  /// No description provided for @offlineSpoken.
  ///
  /// In en, this message translates to:
  /// **'I can\'t chat right now, but I can show your memories and today\'s plan.'**
  String get offlineSpoken;

  /// No description provided for @talkTryAgain.
  ///
  /// In en, this message translates to:
  /// **'I couldn\'t finish our chat. Tap the microphone to try again.'**
  String get talkTryAgain;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @callUnavailable.
  ///
  /// In en, this message translates to:
  /// **'I couldn\'t open the phone app. Please ask someone nearby to help you call.'**
  String get callUnavailable;

  /// No description provided for @nextReminder.
  ///
  /// In en, this message translates to:
  /// **'Next reminder'**
  String get nextReminder;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get viewAll;

  /// No description provided for @nothingNext.
  ///
  /// In en, this message translates to:
  /// **'Nothing else planned today'**
  String get nothingNext;

  /// No description provided for @todaysPlan.
  ///
  /// In en, this message translates to:
  /// **'Today\'s plan'**
  String get todaysPlan;

  /// No description provided for @itemsLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{All done} =1{1 activity left} other{{count} activities left}}'**
  String itemsLeft(int count);

  /// No description provided for @viewPhotos.
  ///
  /// In en, this message translates to:
  /// **'View photos'**
  String get viewPhotos;

  /// No description provided for @family.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get family;

  /// No description provided for @talkToFamily.
  ///
  /// In en, this message translates to:
  /// **'Talk to family'**
  String get talkToFamily;

  /// No description provided for @dailyRoutine.
  ///
  /// In en, this message translates to:
  /// **'Daily routine'**
  String get dailyRoutine;

  /// No description provided for @routineSub.
  ///
  /// In en, this message translates to:
  /// **'Your day, step by step'**
  String get routineSub;

  /// No description provided for @photos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get photos;

  /// No description provided for @videos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get videos;

  /// No description provided for @voiceMemories.
  ///
  /// In en, this message translates to:
  /// **'Voice memories'**
  String get voiceMemories;

  /// No description provided for @playVoice.
  ///
  /// In en, this message translates to:
  /// **'Play voice'**
  String get playVoice;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @talkAboutThis.
  ///
  /// In en, this message translates to:
  /// **'Talk about this'**
  String get talkAboutThis;

  /// No description provided for @previous.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previous;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @voiceMemoryFrom.
  ///
  /// In en, this message translates to:
  /// **'A voice memory from {name}'**
  String voiceMemoryFrom(String name);

  /// No description provided for @recordedOn.
  ///
  /// In en, this message translates to:
  /// **'Recorded on {date}'**
  String recordedOn(String date);

  /// No description provided for @noMemoriesYet.
  ///
  /// In en, this message translates to:
  /// **'No memories yet. Your family can add them.'**
  String get noMemoriesYet;

  /// No description provided for @memoryPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get memoryPlaceholder;

  /// No description provided for @call.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get call;

  /// No description provided for @noFamilyYet.
  ///
  /// In en, this message translates to:
  /// **'No family members added yet.'**
  String get noFamilyYet;

  /// No description provided for @reminderOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get reminderOk;

  /// No description provided for @reminderLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get reminderLater;

  /// No description provided for @didYouTakeIt.
  ///
  /// In en, this message translates to:
  /// **'Did you take it?'**
  String get didYouTakeIt;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @yes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get yes;

  /// No description provided for @no.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get no;

  /// No description provided for @notSure.
  ///
  /// In en, this message translates to:
  /// **'Not sure'**
  String get notSure;

  /// No description provided for @reminderMedicine.
  ///
  /// In en, this message translates to:
  /// **'Time for your medicine'**
  String get reminderMedicine;

  /// No description provided for @reminderRoutine.
  ///
  /// In en, this message translates to:
  /// **'Time for {title}'**
  String reminderRoutine(String title);

  /// No description provided for @reminderSoon.
  ///
  /// In en, this message translates to:
  /// **'In {minutes} minutes: {title}'**
  String reminderSoon(int minutes, String title);

  /// No description provided for @markDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get markDone;

  /// No description provided for @statusDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get statusDone;

  /// No description provided for @statusUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get statusUpcoming;

  /// No description provided for @statusNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get statusNow;

  /// No description provided for @statusMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed'**
  String get statusMissed;

  /// No description provided for @statusSnoozed.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get statusSnoozed;

  /// No description provided for @statusTaken.
  ///
  /// In en, this message translates to:
  /// **'Taken'**
  String get statusTaken;

  /// No description provided for @statusNotTaken.
  ///
  /// In en, this message translates to:
  /// **'Not taken'**
  String get statusNotTaken;

  /// No description provided for @statusOk.
  ///
  /// In en, this message translates to:
  /// **'Seen'**
  String get statusOk;

  /// No description provided for @sosHold.
  ///
  /// In en, this message translates to:
  /// **'Hold to request help'**
  String get sosHold;

  /// No description provided for @sosTapConfirm.
  ///
  /// In en, this message translates to:
  /// **'Tap again to request help'**
  String get sosTapConfirm;

  /// No description provided for @sosCalling.
  ///
  /// In en, this message translates to:
  /// **'Requesting help'**
  String get sosCalling;

  /// No description provided for @sosSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device — sending…'**
  String get sosSaved;

  /// No description provided for @sosSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get sosSending;

  /// No description provided for @sosSentWaiting.
  ///
  /// In en, this message translates to:
  /// **'Sent. Waiting for your family to see it…'**
  String get sosSentWaiting;

  /// No description provided for @sosSentTo.
  ///
  /// In en, this message translates to:
  /// **'Sent to {names}'**
  String sosSentTo(String names);

  /// No description provided for @sosComing.
  ///
  /// In en, this message translates to:
  /// **'{name} has seen it and is responding'**
  String sosComing(String name);

  /// No description provided for @sosNoNetwork.
  ///
  /// In en, this message translates to:
  /// **'No network — will keep trying'**
  String get sosNoNetwork;

  /// No description provided for @sosFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not reach anyone yet — still trying'**
  String get sosFailed;

  /// No description provided for @sosNoCaregivers.
  ///
  /// In en, this message translates to:
  /// **'No caregiver is linked yet. Please call someone nearby.'**
  String get sosNoCaregivers;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @enterPin.
  ///
  /// In en, this message translates to:
  /// **'Caregiver PIN'**
  String get enterPin;

  /// No description provided for @wrongPin.
  ///
  /// In en, this message translates to:
  /// **'That PIN is not right'**
  String get wrongPin;

  /// No description provided for @pairTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect this device'**
  String get pairTitle;

  /// No description provided for @pairBody.
  ///
  /// In en, this message translates to:
  /// **'Ask your caregiver for the 8-digit pairing code from their AUNiM app.'**
  String get pairBody;

  /// No description provided for @pairButton.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get pairButton;

  /// No description provided for @alarmPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'One more step'**
  String get alarmPermissionTitle;

  /// No description provided for @alarmPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Android will now ask to let AUNiM ring your reminders on time. Please turn it on, then come back here.'**
  String get alarmPermissionBody;

  /// No description provided for @alarmPermissionButton.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get alarmPermissionButton;

  /// No description provided for @pairingCode.
  ///
  /// In en, this message translates to:
  /// **'Pairing code'**
  String get pairingCode;

  /// No description provided for @deviceRevoked.
  ///
  /// In en, this message translates to:
  /// **'This device was disconnected by your caregiver.'**
  String get deviceRevoked;

  /// No description provided for @micPermission.
  ///
  /// In en, this message translates to:
  /// **'Please allow the microphone so I can hear you.'**
  String get micPermission;

  /// No description provided for @sayAgain.
  ///
  /// In en, this message translates to:
  /// **'Say again'**
  String get sayAgain;

  /// No description provided for @youSaid.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get youSaid;

  /// No description provided for @nextAt.
  ///
  /// In en, this message translates to:
  /// **'Next: {title} at {time}'**
  String nextAt(String title, String time);

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Companion language'**
  String get language;

  /// No description provided for @voiceSpeed.
  ///
  /// In en, this message translates to:
  /// **'Voice speed'**
  String get voiceSpeed;

  /// No description provided for @slow.
  ///
  /// In en, this message translates to:
  /// **'Slow'**
  String get slow;

  /// No description provided for @normal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get normal;

  /// No description provided for @textSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get textSize;

  /// No description provided for @large.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get large;

  /// No description provided for @extraLarge.
  ///
  /// In en, this message translates to:
  /// **'Extra large'**
  String get extraLarge;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get light;

  /// No description provided for @dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get dark;

  /// No description provided for @reminderHealth.
  ///
  /// In en, this message translates to:
  /// **'Reminder health'**
  String get reminderHealth;

  /// No description provided for @help.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get help;

  /// No description provided for @disconnectDevice.
  ///
  /// In en, this message translates to:
  /// **'Disconnect this device'**
  String get disconnectDevice;

  /// No description provided for @nothingToday.
  ///
  /// In en, this message translates to:
  /// **'Nothing is planned for today.'**
  String get nothingToday;

  /// No description provided for @requestSent.
  ///
  /// In en, this message translates to:
  /// **'Your family has been told.'**
  String get requestSent;
}

class _L10nDelegate extends LocalizationsDelegate<L10n> {
  const _L10nDelegate();

  @override
  Future<L10n> load(Locale locale) {
    return SynchronousFuture<L10n>(lookupL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ta'].contains(locale.languageCode);

  @override
  bool shouldReload(_L10nDelegate old) => false;
}

L10n lookupL10n(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'ta':
      {
        switch (locale.scriptCode) {
          case 'Latn':
            return L10nTaLatn();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return L10nEn();
    case 'ta':
      return L10nTa();
  }

  throw FlutterError(
    'L10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
