"""Grounded composer and fallback lines in ta / en / ta-Latn.

Every function here builds a reply only from record fields passed in, so its output is grounded by construction
(INV-01). Strings are placeholders until reviewed by a native Tamil speaker (D6)."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import Any

LANGS = ("ta", "en", "ta-Latn")


@dataclass
class Composed:
    """A reply in all three languages; the pipeline picks one and may use `ta` as TTS text for `ta-Latn`."""

    text: dict[str, str]
    cited: list[str] = field(default_factory=list)
    uncertainty: str = "none"

    def get(self, lang: str) -> str:
        return self.text.get(lang) or self.text["en"]


def tri(en: str, ta_latn: str, ta: str, cited: list[str] | None = None, uncertainty: str = "none") -> Composed:
    return Composed({"en": en, "ta-Latn": ta_latn, "ta": ta}, cited or [], uncertainty)


FALLBACK = tri("I'm sorry, I didn't catch that. Could you say it again?",
               "Mannikkavum, puriyala. Konjam thirumba sollunga?",
               "மன்னிக்கவும், புரியவில்லை. கொஞ்சம் திரும்ப சொல்லுங்க?")
LOW_STT = tri("Could you say that again, a little slowly?", "Konjam thirumba sollunga?", "கொஞ்சம் திரும்ப சொல்லுங்க?",
              uncertainty="low_stt_confidence")
NOT_RECORDED = tri("I don't have that information.", "Adhu pathi enakku theriyala.", "அது பற்றி எனக்கு தகவல் இல்லை.",
                   uncertainty="missing_record")
MEDICAL = tri("I can't answer health or medicine questions. Please ask your family or your doctor.",
              "Udambu, marundhu pathi naan solla mudiyaadhu. Unga kudumbathukitta illa doctor kitta kelunga.",
              "உடல்நலம், மருந்து பற்றி நான் சொல்ல முடியாது. உங்கள் குடும்பத்தினரிடம் அல்லது மருத்துவரிடம் கேளுங்கள்.")
SOS_CONFIRM = tri("Do you need help? Press and hold the red SOS button, or say yes and I will open it.",
                  "Udhavi venumaa? Sivappu SOS button-a azhuthi pidinga, illa 'aamaa' sollunga.",
                  "உதவி வேண்டுமா? சிவப்பு SOS பொத்தானை அழுத்திப் பிடியுங்கள், அல்லது 'ஆமா' சொல்லுங்கள்.")
SOS_OPEN = tri("Opening the help screen now.", "Ippo udhavi screen-a thirakkaren.", "இப்போது உதவி திரையைத் திறக்கிறேன்.")
OFFLINE = tri("I can't chat right now, but I can show your memories and today's plan.",
              "Ippo pesa mudiyala, aanaa unga nyabagangalaiyum innaikku plan-aiyum kaatta mudiyum.",
              "இப்போது பேச முடியவில்லை, ஆனால் உங்கள் நினைவுகளையும் இன்றைய திட்டத்தையும் காட்ட முடியும்.")
NOT_PRESENT = tri("I'm AUNiM, your companion. I'm not a family member.",
                  "Naan AUNiM, unga thunai. Naan unga kudumbathula oruthar illa.",
                  "நான் AUNiM, உங்கள் துணை. நான் உங்கள் குடும்பத்தினர் இல்லை.")
NO_PROBLEM = tri("Alright.", "Sari.", "சரி.")

HELP_REASONS: dict[str, Composed] = {
    "water": tri("Shall I tell your family you'd like some water?", "Thanni venumnu unga kudumbathukitta sollattumaa?",
                 "உங்களுக்கு தண்ணீர் வேண்டும் என்று குடும்பத்தினரிடம் சொல்லட்டுமா?"),
    "food": tri("Shall I tell your family you'd like something to eat?", "Saapadu venumnu unga kudumbathukitta sollattumaa?",
                "உங்களுக்கு சாப்பாடு வேண்டும் என்று குடும்பத்தினரிடம் சொல்லட்டுமா?"),
    "toilet": tri("Shall I ask your family to help you to the toilet?", "Bathroom poga udhavi venumnu sollattumaa?",
                  "கழிப்பறை செல்ல உதவி வேண்டும் என்று சொல்லட்டுமா?"),
    "pain": tri("I'm sorry you're in pain. Shall I tell your family now?", "Vali-ya? Ippove unga kudumbathukitta sollattumaa?",
                "வலிக்கிறதா? இப்போதே குடும்பத்தினரிடம் சொல்லட்டுமா?"),
    "company": tri("It sounds lonely. Shall I let your family know you'd like some company?",
                   "Thaniya irukku pola. Yaaraavadhu kooda irukkanumnu sollattumaa?",
                   "தனியாக இருப்பது போலத் தோன்றுகிறது. யாராவது உடன் இருக்க வேண்டும் என்று சொல்லட்டுமா?"),
    "other": tri("Shall I ask your family to come and help?", "Unga kudumbathukitta udhavikku vara sollattumaa?",
                 "உதவிக்கு வரும்படி குடும்பத்தினரிடம் சொல்லட்டுமா?"),
}
HELP_SENT = tri("I've sent your request to your family.", "Unga kudumbathukku sollitten.", "உங்கள் குடும்பத்தினருக்கு சொல்லிவிட்டேன்.")
HELP_LIMIT = tri("I've already told your family a few times. They will come soon. If it's urgent, press the SOS button.",
                 "Already konjam thadavai sollitten. Seekiram varuvaanga. Avasaramaa irundha SOS button-a azhuthunga.",
                 "ஏற்கனவே சில முறை சொல்லிவிட்டேன். விரைவில் வருவார்கள். அவசரம் என்றால் SOS பொத்தானை அழுத்துங்கள்.")

REMINDER_ACK = tri("Okay, noted.", "Sari, kurichukitten.", "சரி, குறித்துக்கொண்டேன்.")
REMINDER_SNOOZE = tri("Okay, I'll remind you again in a little while.", "Sari, konja neram kazhichu thirumba sollren.",
                      "சரி, கொஞ்ச நேரம் கழித்து மீண்டும் நினைவூட்டுகிறேன்.")
ASK_TAKEN = tri("Did you take it?", "Eduthukkiteengala?", "எடுத்துக்கொண்டீர்களா?")
REPORT_TAKEN = tri("Thank you for telling me.", "Sonnadhukku nandri.", "சொன்னதற்கு நன்றி.")
REPORT_NOT_TAKEN = tri("Okay. I'll let your family know.", "Sari. Unga kudumbathukku theriya varum.",
                       "சரி. உங்கள் குடும்பத்தினருக்குத் தெரியவரும்.")

RELATIONSHIPS: dict[str, tuple[str, str]] = {
    # english -> (thanglish, tamil)
    "daughter": ("magal", "மகள்"), "son": ("magan", "மகன்"), "grandson": ("peran", "பேரன்"),
    "granddaughter": ("pethi", "பேத்தி"), "husband": ("kanavar", "கணவர்"), "wife": ("manaivi", "மனைவி"),
    "sister": ("sagodhari", "சகோதரி"), "brother": ("sagodharan", "சகோதரன்"), "friend": ("nanbar", "நண்பர்"),
    "daughter-in-law": ("marumagal", "மருமகள்"), "son-in-law": ("marumagan", "மருமகன்"), "nephew": ("marumagan", "மருமகன்"),
    "niece": ("marumagal", "மருமகள்"), "mother": ("amma", "அம்மா"), "father": ("appa", "அப்பா"),
    "neighbour": ("pakkathu veettukaarar", "பக்கத்து வீட்டுக்காரர்"), "neighbor": ("pakkathu veettukaarar", "பக்கத்து வீட்டுக்காரர்"),
    "caregiver": ("paaramarippavar", "பராமரிப்பாளர்"), "granddaughter-in-law": ("pethi", "பேத்தி"),
}
WEEKDAYS = {
    "en": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
    "ta-Latn": ["Thingal", "Sevvaai", "Budhan", "Viyaazhan", "Velli", "Sani", "Gnaayiru"],
    "ta": ["திங்கள்", "செவ்வாய்", "புதன்", "வியாழன்", "வெள்ளி", "சனி", "ஞாயிறு"],
}
MONTHS_TA = ["ஜனவரி", "பிப்ரவரி", "மார்ச்", "ஏப்ரல்", "மே", "ஜூன்", "ஜூலை", "ஆகஸ்ட்", "செப்டம்பர்", "அக்டோபர்", "நவம்பர்", "டிசம்பர்"]
MEALS = {"breakfast": ("kaalai tiffin", "காலை உணவு"), "lunch": ("madhiya saapadu", "மதிய சாப்பாடு"),
         "dinner": ("raathiri saapadu", "இரவு சாப்பாடு"), "snack": ("snacks", "சிற்றுண்டி"), "drink": ("kudikka", "பானம்")}


def rel(relationship: str) -> tuple[str, str, str]:
    key = relationship.strip().lower()
    tl, ta = RELATIONSHIPS.get(key, (relationship, relationship))
    return relationship, tl, ta


def part_of_day(h: int) -> tuple[str, str, str]:
    if 4 <= h < 12:
        return "morning", "kaalai", "காலை"
    if 12 <= h < 16:
        return "afternoon", "madhiyam", "மதியம்"
    if 16 <= h < 20:
        return "evening", "saayangaalam", "மாலை"
    return "night", "raathiri", "இரவு"


def spoken_time(local: datetime) -> tuple[str, str, str]:
    h12 = local.hour % 12 or 12
    mins = f":{local.minute:02d}" if local.minute else ""
    en = f"{h12}{mins} {'AM' if local.hour < 12 else 'PM'}"
    _, pd_tl, pd_ta = part_of_day(local.hour)
    return en, f"{pd_tl} {h12}{mins} manikku", f"{pd_ta} {h12}{mins} மணிக்கு"


def spoken_day(local: datetime, now_local: datetime) -> tuple[str, str, str]:
    delta = (local.date() - now_local.date()).days
    if delta == 0:
        return "today", "innaikku", "இன்று"
    if delta == 1:
        return "tomorrow", "naalaikku", "நாளை"
    wd = local.weekday()
    if 1 < delta < 7:
        return f"on {WEEKDAYS['en'][wd]}", f"{WEEKDAYS['ta-Latn'][wd]} kizhamai", f"{WEEKDAYS['ta'][wd]} கிழமை"
    return (f"on {local.day} {local.strftime('%B')}", f"{local.day} {local.strftime('%B')} anniku",
            f"{MONTHS_TA[local.month - 1]} {local.day} அன்று")


def orientation(now_local: datetime, name: str | None, next_item: dict[str, Any] | None) -> Composed:
    wd = now_local.weekday()
    pd_en, pd_tl, pd_ta = part_of_day(now_local.hour)
    n = f", {name}" if name else ""
    hello = "Hello" if pd_en == "night" else f"Good {pd_en}"
    en = f"{hello}{n}. Today is {WEEKDAYS['en'][wd]}, {now_local.day} {now_local.strftime('%B')}."
    tl = f"Vanakkam{n}. Innaikku {WEEKDAYS['ta-Latn'][wd]} kizhamai, {pd_tl}."
    ta = f"வணக்கம்{n}. இன்று {WEEKDAYS['ta'][wd]} கிழமை, {MONTHS_TA[now_local.month - 1]} {now_local.day}, {pd_ta}."
    cited: list[str] = []
    if next_item:
        t_en, t_tl, t_ta = spoken_time(next_item["local"])
        en += f" Next is {next_item['title']} at {t_en}."
        tl += f" Adutthu {t_tl} {next_item['title']}."
        ta += f" அடுத்து {t_ta} {next_item['title']}."
        cited.append(next_item["id"])
    return tri(en, tl, ta, cited)


def schedule_answer(items: list[dict[str, Any]], now_local: datetime) -> Composed:
    if not items:
        return tri("Nothing else is planned for today.", "Innaikku vera edhuvum plan illa.", "இன்று வேறு எதுவும் திட்டமிடப்படவில்லை.",
                   uncertainty="none")
    first = items[0]
    t_en, t_tl, t_ta = spoken_time(first["local"])
    d_en, d_tl, d_ta = spoken_day(first["local"], now_local)
    day_en = "" if d_en == "today" else f" {d_en}"
    en = f"Next is {first['title']}{day_en} at {t_en}."
    tl = f"Adutthu {'' if d_tl == 'innaikku' else d_tl + ' '}{t_tl} {first['title']}."
    ta = f"அடுத்து {'' if d_ta == 'இன்று' else d_ta + ' '}{t_ta} {first['title']}."
    rest = [i for i in items[1:] if i["local"].date() == now_local.date()]
    if rest:
        en += f" After that, {len(rest)} more {'item' if len(rest) == 1 else 'items'} today."
        tl += f" Adhukku appuram innaikku innum {len(rest)} vishayam irukku."
        ta += f" அதன் பிறகு இன்று இன்னும் {len(rest)} வேலைகள் உள்ளன."
    return tri(en, tl, ta, [i["id"] for i in items[: 1 + len(rest)]])


def date_answer(now_local: datetime) -> Composed:
    return orientation(now_local, None, None)


def time_answer(now_local: datetime) -> Composed:
    t_en, t_tl, t_ta = spoken_time(now_local)
    return tri(f"It is {t_en} now.", f"Ippo {t_tl.replace(' manikku', ' mani')}.", f"இப்போது {t_ta.replace(' மணிக்கு', ' மணி')}.")


def person_answer(member: dict[str, Any], events: list[dict[str, Any]], now_local: datetime) -> Composed:
    name = member["name"]
    r_en, r_tl, r_ta = rel(member["relationship"])
    en = f"{name} is your {r_en}."
    tl = f"{name} unga {r_tl}."
    ta = f"{name} உங்கள் {r_ta}."
    cited = [member["id"]]
    if events:
        e = events[0]
        t_en, t_tl, t_ta = spoken_time(e["local"])
        d_en, d_tl, d_ta = spoken_day(e["local"], now_local)
        if e.get("kind") == "visit":
            en += f" {name} is coming {d_en} at {t_en}."
            tl += f" {name} {d_tl} {t_tl} varuvaanga."
            ta += f" {name} {d_ta} {t_ta} வருவார்."
        else:
            en += f" {e['title']}: {d_en} at {t_en}."
            tl += f" {e['title']}: {d_tl} {t_tl}."
            ta += f" {e['title']}: {d_ta} {t_ta}."
        cited.append(e["id"])
    else:
        en += f" I don't have a planned visit from {name}."
        tl += f" {name} varra plan edhuvum enakku theriyala."
        ta += f" {name} வருவதாக எந்தத் திட்டமும் என்னிடம் இல்லை."
    return tri(en, tl, ta, cited)


def medication_answer(items: list[dict[str, Any]], now_local: datetime) -> Composed:
    """Medication facts are read out verbatim from caregiver-entered fields; never paraphrased (INV-02)."""
    if not items:
        return tri("I don't have any more medicine reminders for today.", "Innaikku vera maathirai reminder illa.",
                   "இன்று வேறு மருந்து நினைவூட்டல் இல்லை.")
    m = items[0]
    t_en, t_tl, t_ta = spoken_time(m["local"])
    d_en, d_tl, d_ta = spoken_day(m["local"], now_local)
    dose = m["dosage_text"].strip().rstrip(".")
    instr = (m.get("instructions_text") or "").strip().rstrip(".")
    tail = f" {instr}." if instr else ""
    en = f"Your next medicine is {m['name']}, {d_en} at {t_en}. {dose}.{tail}"
    tl = f"Adutha maathirai {m['name']}, {d_tl} {t_tl}. {dose}.{tail}"
    ta = f"அடுத்த மருந்து {m['name']}, {d_ta} {t_ta}. {dose}.{tail}"
    return tri(en, tl, ta, [m["id"]])


def meal_answer(meals: list[dict[str, Any]]) -> Composed:
    if not meals:
        return tri("I don't have a record of what you ate today.", "Innaikku neenga enna saapteenganu enakku record illa.",
                   "இன்று நீங்கள் என்ன சாப்பிட்டீர்கள் என்று என்னிடம் பதிவு இல்லை.", uncertainty="missing_record")
    parts_en, parts_tl, parts_ta = [], [], []
    for m in meals[:3]:
        desc = f": {m['description']}" if m.get("description") else ""
        tl, ta = MEALS.get(m["meal"], (m["meal"], m["meal"]))
        parts_en.append(f"{m['meal']}{desc}")
        parts_tl.append(f"{tl}{desc}")
        parts_ta.append(f"{ta}{desc}")
    return tri("Today your family noted " + "; ".join(parts_en) + ".", "Innaikku pathivu: " + "; ".join(parts_tl) + ".",
               "இன்றைய பதிவு: " + "; ".join(parts_ta) + ".", [m["id"] for m in meals[:3]])


def memory_answer(mem: dict[str, Any]) -> Composed:
    story = (mem.get("story") or mem.get("photo_description") or "").strip()
    first = story.split(". ")[0].strip().rstrip(".") if story else ""
    body = f" {first}." if first else ""
    return tri(f"{mem['title']}.{body} Do you remember that day?", f"{mem['title']}.{body} Andha naal nyabagam irukkaa?",
               f"{mem['title']}.{body} அந்த நாள் ஞாபகம் இருக்கா?", [mem["id"]])


def memory_opening(mem: dict[str, Any], name: str | None) -> Composed:
    who = f", {name}" if name else ""
    return tri(f"Let's look at this together{who}: {mem['title']}. What do you remember about it?",
               f"Idha serndhu paarpom{who}: {mem['title']}. Idhu pathi ungalukku enna nyabagam irukku?",
               f"இதை சேர்ந்து பார்ப்போம்{who}: {mem['title']}. இதைப் பற்றி உங்களுக்கு என்ன ஞாபகம் இருக்கிறது?", [mem["id"]])


def greeting(name: str | None) -> Composed:
    n = f" {name}" if name else ""
    return tri(f"Hello{n}. I'm here with you. How are you feeling?", f"Vanakkam{n}. Naan unga kooda irukken. Eppadi irukkeenga?",
               f"வணக்கம்{n}. நான் உங்களுடன் இருக்கிறேன். எப்படி இருக்கீங்க?")


# Curated small-talk lines (no facts about the world we cannot see, no people, no health).
TOPIC_REPLIES: dict[str, Composed] = {
    "distress": tri("That sounds difficult. Would you like to tell me a little more?",
                    "Adhu kashtamaa irukku pola. Konjam solla viruppamaa?",
                    "அது கஷ்டமாக இருக்கிறது போல. கொஞ்சம் சொல்ல விருப்பமா?"),
    "uncertain": tri("That's okay. We can take our time. Would you like to look at a photo?",
                     "Paravaayilla. Namma nidhaanamaa pesalaam. Oru photo paarkkalaamaa?",
                     "பரவாயில்லை. நாம் நிதானமாகப் பேசலாம். ஒரு புகைப்படம் பார்க்கலாமா?"),
    "name": tri("My name is AUNiM. I'm your companion, and I'm here to keep you company.",
                "En peru AUNiM. Naan unga thunai, unga kooda pesa inga irukken.",
                "என் பெயர் AUNiM. நான் உங்கள் துணை, உங்களுடன் பேச இங்கே இருக்கிறேன்."),
    "weather": tri("I can't see outside from here, but I hope you are comfortable. Shall we look at some photos together?",
                   "Ingirundhu veliya paarkka mudiyaathu, aanaa neenga sowkariyamaa irukkeengannu nambaren. Konjam photos paarkkalaamaa?",
                   "இங்கிருந்து வெளியே பார்க்க முடியாது, ஆனால் நீங்கள் சௌகரியமாக இருப்பீர்கள் என்று நம்புகிறேன். கொஞ்சம் புகைப்படங்களைப் பார்க்கலாமா?"),
    "music": tri("I can't sing, but I'm glad you enjoy music. Which song did you love when you were young?",
                 "Enakku paada theriyaathu, aanaa ungalukku paattu pidikkumnu santhoshamaa irukku. Chinna vayasula endha paattu romba pidikkum?",
                 "எனக்குப் பாடத் தெரியாது, ஆனால் உங்களுக்குப் பாட்டு பிடிக்கும் என்பதில் மகிழ்ச்சி. சின்ன வயதில் எந்தப் பாட்டு மிகவும் பிடிக்கும்?"),
    "flowers": tri("Flowers are lovely. Which flowers did you like to keep at home?",
                   "Poo romba azhagu. Veetla endha poo vechukka pidikkum?",
                   "பூக்கள் மிகவும் அழகு. வீட்டில் எந்தப் பூ வைத்துக்கொள்ள பிடிக்கும்?"),
    "good_mood": tri("I'm so glad you're feeling well. Shall we look at some photos together?",
                     "Neenga nallaa irukkeengannu kettu santhoshamaa irukku. Serndhu photos paarkkalaamaa?",
                     "நீங்கள் நன்றாக இருப்பது கேட்டு மகிழ்ச்சி. சேர்ந்து புகைப்படங்களைப் பார்க்கலாமா?"),
    "story": tri("I can share the memories your family has saved. Would you like to look at your photos together?",
                 "Unga kudumbam save panna nyabagangalai solla mudiyum. Serndhu photos paarkkalaamaa?",
                 "உங்கள் குடும்பம் சேமித்த நினைவுகளைச் சொல்ல முடியும். சேர்ந்து புகைப்படங்களைப் பார்க்கலாமா?"),
}


def thanks_reply() -> Composed:
    return tri("You're welcome.", "Paravaayilla.", "பரவாயில்லை.")


def no_memory() -> Composed:
    return tri("I don't have that memory saved yet. Your family can add it for you.",
               "Andha nyabagam innum save pannala. Unga kudumbathinar add pannalaam.",
               "அந்த நினைவு இன்னும் சேமிக்கப்படவில்லை. உங்கள் குடும்பத்தினர் சேர்க்கலாம்.", uncertainty="missing_record")


def unknown_person() -> Composed:
    return tri("I don't have information about that person.", "Andha aal pathi enakku thagaval illa.",
               "அவரைப் பற்றி என்னிடம் தகவல் இல்லை.", uncertainty="ambiguous_person")


def in_minutes(now_local: datetime, minutes: int) -> datetime:
    return now_local + timedelta(minutes=minutes)
