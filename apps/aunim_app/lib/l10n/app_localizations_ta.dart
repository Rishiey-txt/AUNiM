// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Tamil (`ta`).
class L10nTa extends L10n {
  L10nTa([String locale = 'ta']) : super(locale);

  @override
  String get connectTitle => 'AUNiM-ஐ இணைக்கவும்';

  @override
  String get connectSubtitle =>
      'இந்த AUNiM சேவையகத்திற்கு உங்கள் குடும்பம் அமைத்த API விசையை உள்ளிடவும்.';

  @override
  String get connectHint => 'API விசை';

  @override
  String get connectButton => 'இணை';

  @override
  String get connectServerLink => 'சேவையக முகவரி';

  @override
  String get connectDontHaveKey =>
      'விசை இல்லையா? இந்த AUNiM சேவையகத்தை அமைத்தவரிடம் கேளுங்கள்.';

  @override
  String get connectError =>
      'அது வேலை செய்யவில்லை. விசையைச் சரிபார்த்து மீண்டும் முயற்சிக்கவும்.';

  @override
  String get landingHeroLine1 => 'ஒரு பழக்கமான குரல்,';

  @override
  String get landingHeroLine2 => 'கைக்கு அருகில்';

  @override
  String get landingHeroBody =>
      'பேசுங்கள், அடுத்து என்ன என்று கேளுங்கள், குடும்பத்துடன் நெருக்கமாக இருங்கள்.';

  @override
  String get landingGetStarted => 'தொடங்குங்கள்';

  @override
  String get landingLearnMore => 'மேலும் அறிக';

  @override
  String get landingVoiceLanguages =>
      'தமிழ், ஆங்கிலம் மற்றும் தங்க்லிஷில் குரல்';

  @override
  String get landingNavVoice => 'குரல்';

  @override
  String get landingNavMemories => 'நினைவுகள்';

  @override
  String get landingNavReminders => 'நினைவூட்டல்கள்';

  @override
  String get landingNavCare => 'பராமரிப்பு';

  @override
  String get landingRevokedNotice =>
      'இந்த சாதனம் ஒரு பராமரிப்பாளரால் துண்டிக்கப்பட்டது. அதன் உள்ளூர் நோயாளி தரவு அழிக்கப்பட்டது.';

  @override
  String get landingOk => 'சரி';

  @override
  String get landingAboutTitle => 'AUNiM என்ன செய்கிறது';

  @override
  String get landingAboutVoiceTitle =>
      'தமிழ், ஆங்கிலம் மற்றும் தங்க்லிஷில் பேசுகிறது';

  @override
  String get landingAboutVoiceBody =>
      'உங்கள் குடும்பம் பதிவு செய்த தகவலில் இருந்து மட்டுமே பதிலளிக்கிறது — யூகிப்பதற்குப் பதிலாக \"எனக்குத் தெரியாது\" என்கிறது.';

  @override
  String get landingAboutRemindersTitle => 'உண்மையில் ஒலிக்கும் நினைவூட்டல்கள்';

  @override
  String get landingAboutRemindersBody =>
      'சாதனத்திலேயே திட்டமிடப்பட்டது, எனவே ஆப் மூடப்பட்டும், ஆஃப்லைனிலும், மறுதொடக்கத்திற்குப் பிறகும் வேலை செய்யும்.';

  @override
  String get landingAboutMemoriesTitle => 'குடும்ப நினைவுகள்';

  @override
  String get landingAboutMemoriesBody =>
      'புகைப்படங்கள், கதைகள் மற்றும் பதிவு செய்யப்பட்ட குரல்கள், பராமரிப்பாளர்களால் தேர்ந்தெடுக்கப்பட்டு ஆஃப்லைனில் கிடைக்கும்.';

  @override
  String get landingAboutSosTitle => 'நேர்மையான SOS';

  @override
  String get landingAboutSosBody =>
      'ஒரு பராமரிப்பாளரின் தொலைபேசி உண்மையில் பெற்றிருக்கும்போது மட்டுமே \"அனுப்பப்பட்டது\" எனக் காட்டுகிறது.';

  @override
  String get landingAboutDisclaimer =>
      'AUNiM ஒரு துணை மற்றும் பராமரிப்பு-ஒருங்கிணைப்புக் கருவி. இது நோயறிதல் செய்யாது அல்லது மருத்துவ ஆலோசனை தராது.';

  @override
  String get serverSheetTitle => 'AUNiM சேவையகம்';

  @override
  String get serverSheetBody =>
      'அதே Wi-Fi-யில் உள்ள தொலைபேசிகளும் டேப்லெட்டுகளும் கணினியின் முகவரியைப் பயன்படுத்தும், எ.கா. http://192.168.1.20:8000';

  @override
  String get serverSheetLabel => 'சேவையக URL';

  @override
  String get serverSheetReset => 'மீட்டமை';

  @override
  String get serverSheetSave => 'சேமி';

  @override
  String get appTagline => 'ஒளிமயமான நாட்களுக்கான AI துணை';

  @override
  String get navHome => 'முகப்பு';

  @override
  String get navMemories => 'நினைவுகள்';

  @override
  String get navToday => 'இன்று';

  @override
  String get sos => 'SOS';

  @override
  String greeting(String part, String name) {
    String _temp0 = intl.Intl.selectLogic(part, {
      'morning': 'காலை வணக்கம்',
      'afternoon': 'மதிய வணக்கம்',
      'evening': 'மாலை வணக்கம்',
      'other': 'வணக்கம்',
    });
    return '$_temp0, $name';
  }

  @override
  String weekdayPart(String weekday, String part) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'mon': 'திங்கள்',
      'tue': 'செவ்வாய்',
      'wed': 'புதன்',
      'thu': 'வியாழன்',
      'fri': 'வெள்ளி',
      'sat': 'சனி',
      'other': 'ஞாயிறு',
    });
    String _temp1 = intl.Intl.selectLogic(part, {
      'morning': 'காலை',
      'afternoon': 'மதியம்',
      'evening': 'மாலை',
      'other': 'இரவு',
    });
    return '$_temp0 கிழமை, $_temp1';
  }

  @override
  String get talkToAunim => 'AUNiM-உடன் பேசுங்கள்';

  @override
  String get tapAndSpeak => 'தொட்டு பேசுங்கள்';

  @override
  String get listening => 'கேட்கிறேன்…';

  @override
  String get thinking => 'யோசிக்கிறேன்…';

  @override
  String get speaking => 'பேசுகிறேன்…';

  @override
  String get tapToStop => 'நிறுத்த தொடுங்கள்';

  @override
  String get offlineStatus =>
      'இணையம் இல்லை — நினைவுகளையும் இன்றைய திட்டத்தையும் காட்ட முடியும்';

  @override
  String get offlineSpoken =>
      'இப்போது பேச முடியவில்லை, ஆனால் உங்கள் நினைவுகளையும் இன்றைய திட்டத்தையும் காட்ட முடியும்.';

  @override
  String get talkTryAgain =>
      'நம்மால் இப்போது பேசி முடிக்க முடியவில்லை. மீண்டும் முயற்சிக்க மைக்ரோஃபோனைத் தொடுங்கள்.';

  @override
  String get tryAgain => 'மீண்டும் முயற்சிக்கவும்';

  @override
  String get callUnavailable =>
      'தொலைபேசி செயலியைத் திறக்க முடியவில்லை. அழைக்க அருகில் உள்ளவரிடம் உதவி கேளுங்கள்.';

  @override
  String get nextReminder => 'அடுத்த நினைவூட்டல்';

  @override
  String get viewAll => 'அனைத்தும் பார்';

  @override
  String get nothingNext => 'இன்று வேறு எதுவும் இல்லை';

  @override
  String get todaysPlan => 'இன்றைய திட்டம்';

  @override
  String itemsLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count செயல்கள் மீதம்',
      one: '1 செயல் மீதம்',
      zero: 'எல்லாம் முடிந்தது',
    );
    return '$_temp0';
  }

  @override
  String get viewPhotos => 'புகைப்படங்கள்';

  @override
  String get family => 'குடும்பம்';

  @override
  String get talkToFamily => 'குடும்பத்துடன் பேசுங்கள்';

  @override
  String get dailyRoutine => 'தினசரி பழக்கம்';

  @override
  String get routineSub => 'உங்கள் நாள், படிப்படியாக';

  @override
  String get photos => 'புகைப்படங்கள்';

  @override
  String get videos => 'காணொளிகள்';

  @override
  String get voiceMemories => 'குரல் நினைவுகள்';

  @override
  String get playVoice => 'குரலைக் கேளுங்கள்';

  @override
  String get stop => 'நிறுத்து';

  @override
  String get talkAboutThis => 'இதைப் பற்றி பேசலாம்';

  @override
  String get previous => 'முந்தையது';

  @override
  String get next => 'அடுத்தது';

  @override
  String voiceMemoryFrom(String name) {
    return '$name அவர்களின் குரல் நினைவு';
  }

  @override
  String recordedOn(String date) {
    return 'பதிவு செய்தது $date';
  }

  @override
  String get noMemoriesYet =>
      'இன்னும் நினைவுகள் இல்லை. உங்கள் குடும்பத்தினர் சேர்க்கலாம்.';

  @override
  String get memoryPlaceholder => 'நினைவு';

  @override
  String get call => 'அழை';

  @override
  String get noFamilyYet => 'இன்னும் குடும்பத்தினர் சேர்க்கப்படவில்லை.';

  @override
  String get reminderOk => 'சரி';

  @override
  String get reminderLater => 'கொஞ்சம் அப்புறம்';

  @override
  String get didYouTakeIt => 'எடுத்துக்கொண்டீர்களா?';

  @override
  String get cancel => 'வேண்டாம்';

  @override
  String get yes => 'ஆமா';

  @override
  String get no => 'இல்லை';

  @override
  String get notSure => 'தெரியவில்லை';

  @override
  String get reminderMedicine => 'மருந்து எடுக்கும் நேரம்';

  @override
  String reminderRoutine(String title) {
    return '$title நேரம்';
  }

  @override
  String reminderSoon(int minutes, String title) {
    return 'இன்னும் $minutes நிமிடங்களில்: $title';
  }

  @override
  String get markDone => 'முடிந்தது';

  @override
  String get statusDone => 'முடிந்தது';

  @override
  String get statusUpcoming => 'வரவிருக்கிறது';

  @override
  String get statusNow => 'இப்போது';

  @override
  String get statusMissed => 'தவறியது';

  @override
  String get statusSnoozed => 'பிறகு';

  @override
  String get statusTaken => 'எடுத்தேன்';

  @override
  String get statusNotTaken => 'எடுக்கவில்லை';

  @override
  String get statusOk => 'பார்த்தேன்';

  @override
  String get sosHold => 'உதவிக்கு அழுத்திப் பிடியுங்கள்';

  @override
  String get sosTapConfirm => 'உதவிக்கு மீண்டும் தொடுங்கள்';

  @override
  String get sosCalling => 'உதவி கேட்கிறேன்';

  @override
  String get sosSaved => 'இந்த சாதனத்தில் சேமித்தது — அனுப்புகிறேன்…';

  @override
  String get sosSending => 'அனுப்புகிறேன்…';

  @override
  String get sosSentWaiting =>
      'அனுப்பியாச்சு. குடும்பத்தினர் பார்க்கக் காத்திருக்கிறேன்…';

  @override
  String sosSentTo(String names) {
    return '$names அவர்களுக்கு அனுப்பப்பட்டது';
  }

  @override
  String sosComing(String name) {
    return '$name பார்த்துவிட்டார், உதவி வருகிறது';
  }

  @override
  String get sosNoNetwork => 'இணையம் இல்லை — தொடர்ந்து முயற்சிக்கிறேன்';

  @override
  String get sosFailed => 'இன்னும் யாரையும் அடைய முடியவில்லை — முயற்சிக்கிறேன்';

  @override
  String get sosNoCaregivers =>
      'பராமரிப்பாளர் இணைக்கப்படவில்லை. அருகில் உள்ளவரை அழையுங்கள்.';

  @override
  String get close => 'மூடு';

  @override
  String get settings => 'அமைப்புகள்';

  @override
  String get enterPin => 'பராமரிப்பாளர் PIN';

  @override
  String get wrongPin => 'PIN தவறு';

  @override
  String get pairTitle => 'இந்த சாதனத்தை இணைக்கவும்';

  @override
  String get pairBody =>
      'உங்கள் பராமரிப்பாளரிடம் 8 இலக்க இணைப்புக் குறியீட்டைக் கேளுங்கள்.';

  @override
  String get pairButton => 'இணை';

  @override
  String get alarmPermissionTitle => 'இன்னும் ஒரு படி';

  @override
  String get alarmPermissionBody =>
      'AUNiM உங்கள் நினைவூட்டல்களைச் சரியான நேரத்தில் அழைக்க Android இப்போது அனுமதி கேட்கும். தயவுசெய்து அதை இயக்கி, பிறகு இங்கு திரும்பி வாருங்கள்.';

  @override
  String get alarmPermissionButton => 'தொடரவும்';

  @override
  String get pairingCode => 'இணைப்புக் குறியீடு';

  @override
  String get deviceRevoked =>
      'உங்கள் பராமரிப்பாளர் இந்த சாதனத்தைத் துண்டித்துள்ளார்.';

  @override
  String get micPermission => 'நான் கேட்க மைக்ரோஃபோனை அனுமதியுங்கள்.';

  @override
  String get sayAgain => 'மீண்டும் சொல்';

  @override
  String get youSaid => 'நீங்கள்';

  @override
  String nextAt(String title, String time) {
    return 'அடுத்து: $time மணிக்கு $title';
  }

  @override
  String get language => 'மொழி';

  @override
  String get voiceSpeed => 'குரல் வேகம்';

  @override
  String get slow => 'மெதுவாக';

  @override
  String get normal => 'சாதாரண';

  @override
  String get textSize => 'எழுத்து அளவு';

  @override
  String get large => 'பெரியது';

  @override
  String get extraLarge => 'மிகப் பெரியது';

  @override
  String get theme => 'தோற்றம்';

  @override
  String get light => 'வெளிச்சம்';

  @override
  String get dark => 'இருள்';

  @override
  String get reminderHealth => 'நினைவூட்டல் நிலை';

  @override
  String get help => 'உதவி';

  @override
  String get disconnectDevice => 'இந்த சாதனத்தைத் துண்டி';

  @override
  String get nothingToday => 'இன்று எதுவும் திட்டமிடப்படவில்லை.';

  @override
  String get requestSent => 'உங்கள் குடும்பத்தினருக்குச் சொல்லப்பட்டது.';
}

/// The translations for Tamil, using the Latin script (`ta_Latn`).
class L10nTaLatn extends L10nTa {
  L10nTaLatn() : super('ta_Latn');

  @override
  String get appTagline => 'Brighter days-kkaana AI thunai';

  @override
  String get navHome => 'Home';

  @override
  String get navMemories => 'Nyabagangal';

  @override
  String get navToday => 'Innaikku';

  @override
  String get sos => 'SOS';

  @override
  String greeting(String part, String name) {
    String _temp0 = intl.Intl.selectLogic(part, {
      'morning': 'Kaalai vanakkam',
      'afternoon': 'Madhiya vanakkam',
      'evening': 'Maalai vanakkam',
      'other': 'Vanakkam',
    });
    return '$_temp0, $name';
  }

  @override
  String weekdayPart(String weekday, String part) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'mon': 'Thingal',
      'tue': 'Sevvaai',
      'wed': 'Budhan',
      'thu': 'Viyaazhan',
      'fri': 'Velli',
      'sat': 'Sani',
      'other': 'Gnaayiru',
    });
    String _temp1 = intl.Intl.selectLogic(part, {
      'morning': 'kaalai',
      'afternoon': 'madhiyam',
      'evening': 'saayangaalam',
      'other': 'raathiri',
    });
    return '$_temp0 kizhamai, $_temp1';
  }

  @override
  String get talkToAunim => 'AUNiM kooda pesunga';

  @override
  String get tapAndSpeak => 'Thottu pesunga';

  @override
  String get listening => 'Kekkaren…';

  @override
  String get thinking => 'Yosikkaren…';

  @override
  String get speaking => 'Pesaren…';

  @override
  String get tapToStop => 'Niruththa thodunga';

  @override
  String get offlineStatus =>
      'Offline — nyabagangalaiyum innaikku plan-aiyum kaatta mudiyum';

  @override
  String get offlineSpoken =>
      'Ippo pesa mudiyala, aanaa unga nyabagangalaiyum innaikku plan-aiyum kaatta mudiyum.';

  @override
  String get talkTryAgain =>
      'Ippo namma pesa mudiyala. Thirumba muyarchi panna microphone-a thodunga.';

  @override
  String get tryAgain => 'Thirumba muyarchikkavum';

  @override
  String get callUnavailable =>
      'Phone app-a thirakka mudiyala. Call panna pakkathula irukkuravangakitta udhavi kelunga.';

  @override
  String get nextReminder => 'Adutha reminder';

  @override
  String get viewAll => 'Ellaam paarunga';

  @override
  String get nothingNext => 'Innaikku vera edhuvum illa';

  @override
  String get todaysPlan => 'Innaikku plan';

  @override
  String itemsLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Innum $count irukku',
      one: 'Innum 1 irukku',
      zero: 'Ellaam mudinjudhu',
    );
    return '$_temp0';
  }

  @override
  String get viewPhotos => 'Photos paarunga';

  @override
  String get family => 'Kudumbam';

  @override
  String get talkToFamily => 'Kudumbathoda pesunga';

  @override
  String get dailyRoutine => 'Dhinasari routine';

  @override
  String get routineSub => 'Unga naal, padippadiyaa';

  @override
  String get photos => 'Photos';

  @override
  String get videos => 'Videos';

  @override
  String get voiceMemories => 'Kural nyabagangal';

  @override
  String get playVoice => 'Kural kelunga';

  @override
  String get stop => 'Niruththu';

  @override
  String get talkAboutThis => 'Idha pathi pesalaam';

  @override
  String get previous => 'Munnadi';

  @override
  String get next => 'Adutthu';

  @override
  String voiceMemoryFrom(String name) {
    return '$name-oda kural nyabagam';
  }

  @override
  String recordedOn(String date) {
    return 'Record pannadhu $date';
  }

  @override
  String get noMemoriesYet =>
      'Innum nyabagangal illa. Unga kudumbathinar serkkalaam.';

  @override
  String get memoryPlaceholder => 'Nyabagam';

  @override
  String get call => 'Call';

  @override
  String get noFamilyYet => 'Innum kudumbathinar serkkala.';

  @override
  String get reminderOk => 'Sari';

  @override
  String get reminderLater => 'Konjam aprom';

  @override
  String get didYouTakeIt => 'Eduthukkiteengala?';

  @override
  String get cancel => 'Vendaam';

  @override
  String get yes => 'Aamaa';

  @override
  String get no => 'Illai';

  @override
  String get notSure => 'Theriyala';

  @override
  String get reminderMedicine => 'Maathirai edukkira neram';

  @override
  String reminderRoutine(String title) {
    return '$title neram';
  }

  @override
  String reminderSoon(int minutes, String title) {
    return 'Innum $minutes nimishathula: $title';
  }

  @override
  String get markDone => 'Mudinjudhu';

  @override
  String get statusDone => 'Mudinjudhu';

  @override
  String get statusUpcoming => 'Varum';

  @override
  String get statusNow => 'Ippo';

  @override
  String get statusMissed => 'Thavariyadhu';

  @override
  String get statusSnoozed => 'Aprom';

  @override
  String get statusTaken => 'Eduthutten';

  @override
  String get statusNotTaken => 'Edukkala';

  @override
  String get statusOk => 'Paathen';

  @override
  String get sosHold => 'Udhavikku azhuthi pidinga';

  @override
  String get sosTapConfirm => 'Udhavikku thirumba thodunga';

  @override
  String get sosCalling => 'Udhavi ketkiren';

  @override
  String get sosSaved => 'Indha device-la save aachu — anuppuren…';

  @override
  String get sosSending => 'Anuppuren…';

  @override
  String get sosSentWaiting => 'Anuppiyaachu. Kudumbam paakka kaathirukken…';

  @override
  String sosSentTo(String names) {
    return '$names-kku anuppiyaachu';
  }

  @override
  String sosComing(String name) {
    return '$name paathuttaanga, udhavi varudhu';
  }

  @override
  String get sosNoNetwork => 'Network illa — thodarndhu try pannuren';

  @override
  String get sosFailed => 'Innum yaaraiyum reach panna mudiyala — try pannuren';

  @override
  String get sosNoCaregivers =>
      'Caregiver link aagala. Pakkathula irukkuravangala koopidunga.';

  @override
  String get close => 'Moodu';

  @override
  String get settings => 'Settings';

  @override
  String get enterPin => 'Caregiver PIN';

  @override
  String get wrongPin => 'PIN thappu';

  @override
  String get pairTitle => 'Indha device-a connect pannunga';

  @override
  String get pairBody => 'Unga caregiver-kitta 8-digit pairing code kelunga.';

  @override
  String get pairButton => 'Connect';

  @override
  String get pairingCode => 'Pairing code';

  @override
  String get deviceRevoked =>
      'Unga caregiver indha device-a disconnect pannittaanga.';

  @override
  String get micPermission => 'Naan kekka microphone-a allow pannunga.';

  @override
  String get sayAgain => 'Thirumba sollu';

  @override
  String get youSaid => 'Neenga';

  @override
  String nextAt(String title, String time) {
    return 'Adutthu: $time-ku $title';
  }

  @override
  String get language => 'Mozhi';

  @override
  String get voiceSpeed => 'Kural vegam';

  @override
  String get slow => 'Medhuvaa';

  @override
  String get normal => 'Saadharanam';

  @override
  String get textSize => 'Ezhuthu alavu';

  @override
  String get large => 'Periyadhu';

  @override
  String get extraLarge => 'Romba periyadhu';

  @override
  String get theme => 'Theme';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get reminderHealth => 'Reminder nilai';

  @override
  String get help => 'Udhavi';

  @override
  String get disconnectDevice => 'Indha device-a disconnect pannu';

  @override
  String get nothingToday => 'Innaikku edhuvum plan illa.';

  @override
  String get requestSent => 'Unga kudumbathukku sollitten.';
}
