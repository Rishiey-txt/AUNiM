"""Deterministic-first intent router (T4.4). The LLM is consulted only when no rule matches, and its output is
constrained to the intent enum by a JSON schema."""

from __future__ import annotations

import re
from dataclasses import dataclass

from aunim.ai_gateway.language import words

INTENTS = ("smalltalk", "memory_request", "person_question", "schedule_question", "medication_question", "meal_question",
           "reminder_response", "help_request", "sos", "out_of_scope", "repeat")


@dataclass(frozen=True)
class IntentResult:
    intent: str
    source: str  # rule | llm | default
    detail: str | None = None  # sub-intent: date/time, yes/no/later, help reason, etc.


def _has(text: str, terms: tuple[str, ...]) -> bool:
    low = text.lower()
    toks = {w.lower() for w in words(text)}
    for t in terms:
        if " " in t or not t.isascii():
            if t in low:
                return True
        elif t in toks:
            return True
    return False


SOS = ("help me", "emergency", "i fell", "i have fallen", "fallen down", "can't breathe", "cannot breathe", "chest pain",
       "ambulance", "save me", "udhavi", "uthavi", "kaapathunga", "kapathunga", "kaapaathunga", "vizhunthutten",
       "vizhundhutten", "moochu vida mudiyala", "nenju vali", "உதவி", "காப்பாத்துங்க", "காப்பாற்றுங்கள்", "காப்பாத்து",
       "விழுந்துட்டேன்", "விழுந்துவிட்டேன்", "நெஞ்சு வலி", "மூச்சு விட முடியல")
YES = ("yes", "yeah", "ok", "okay", "sure", "done", "sari", "seri", "aamaa", "aama", "aamam", "haan", "took", "taken",
       "eduthuten", "eduthutten", "saapten", "ஆமா", "ஆமாம்", "சரி", "எடுத்துட்டேன்", "எடுத்தேன்")
NO = ("no", "not yet", "nope", "illa", "illai", "illaiye", "innum illa", "edukkala", "இல்லை", "இல்ல", "இன்னும் இல்ல",
      "எடுக்கல")
LATER = ("later", "after some time", "wait", "aprom", "apram", "appuram", "konjam aprom", "konja neram", "அப்புறம்",
         "கொஞ்சம் அப்புறம்", "பிறகு")
UNSURE = ("not sure", "don't know", "dont know", "theriyala", "theriyadhu", "தெரியல", "தெரியாது")
REPEAT = ("say again", "say that again", "repeat", "pardon", "thirumba sollu", "thirumba sollunga", "marubadiyum",
          "திரும்ப சொல்லு", "திரும்ப சொல்லுங்க", "மறுபடியும்")
HELP: dict[str, tuple[str, ...]] = {
    "water": ("water", "thirsty", "thanni", "thaneer", "தண்ணீர்", "தண்ணி"),
    "toilet": ("toilet", "bathroom", "restroom", "kakkoos", "கழிப்பறை", "பாத்ரூம்"),
    "food": ("hungry", "pasikudhu", "pasikkudhu", "pasi", "பசிக்குது", "பசி"),
    "pain": ("pain", "hurts", "aching", "vali", "valikkudhu", "valikudhu", "வலி", "வலிக்குது"),
    "company": ("lonely", "alone", "thaniya", "thanimaiya", "தனியா", "தனிமை"),
}
NEED = ("want", "need", "give", "get me", "bring", "venum", "vennum", "kudu", "kudunga", "kondu vaa", "வேணும்", "வேண்டும்",
        "குடு", "கொடு")
MEDICATION = ("medicine", "medicines", "tablet", "tablets", "pill", "pills", "medication", "maathirai", "mathirai",
              "marundhu", "marunthu", "மாத்திரை", "மருந்து")
MEAL_PAST = ("what did i eat", "did i eat", "have i eaten", "ate today", "eaten", "saapteena", "saapitena", "saapittena",
             "saapten", "enna saapten", "sapten", "சாப்பிட்டேனா", "என்ன சாப்பிட்டேன்", "சாப்பிட்டேன்")
SCHEDULE = ("what's next", "whats next", "what is next", "today's plan", "plan", "schedule", "what do i have", "anything today",
            "adutthu", "aduthu", "enna irukku", "innaikku enna", "programme", "program", "அடுத்து", "இன்று என்ன",
            "இன்னைக்கு என்ன", "திட்டம்", "when is", "eppo", "எப்போ", "what time is")
DATE = ("what day", "which day", "what is the date", "today's date", "enna kizhamai", "enna thethi", "innaikku enna naal",
        "என்ன கிழமை", "என்ன தேதி", "இன்று என்ன நாள்")
TIME = ("what time", "time now", "mani enna", "enna mani", "ippo mani", "மணி என்ன", "என்ன மணி")
MEMORY = ("remember", "memory", "memories", "story", "tell me about", "old days", "photo", "nyabagam", "gnabagam",
          "niyabagam", "kathai", "kadhai", "pazhaya", "ஞாபகம்", "நினைவு", "கதை", "பழைய", "wedding", "kalyanam", "கல்யாணம்",
          "திருமணம்")
# A story request with no saved memory behind it is small talk, not a missing memory.
GENERIC_STORY = ("story", "kathai", "kadhai", "கதை")


def is_explicit_memory(text: str) -> bool:
    return _has(text, tuple(t for t in MEMORY if t not in GENERIC_STORY))


# Common small-talk topics answered from curated lines (fallbacks.TOPIC_REPLIES), never from the model's imagination.
SMALLTALK_TOPICS: dict[str, tuple[str, ...]] = {
    "distress": ("sad", "upset", "worried", "afraid", "scared", "confused", "miss my", "miss him", "miss her",
                 "kavalai", "bayama", "kashtama", "romba sogam",
                 "கவலை", "பயமா", "சோகமா", "சோகமாக", "கஷ்டமா"),
    "uncertain": ("i don't know", "i dont know", "i can't remember", "i cant remember", "not sure",
                  "theriyala", "theriyadhu", "nyabagam illa", "gnabagam illa", "தெரியல", "தெரியாது",
                  "ஞாபகம் இல்லை"),
    "name": ("your name", "un peru", "unga peru", "unoda peru", "unnoda peru", "உன் பெயர்", "உங்க பெயர்", "உன் பேரு",
             "உங்க பேரு", "உங்கள் பெயர்"),
    "weather": ("weather", "hot", "heat", "rain", "raining", "cold", "sunny", "veyil", "veyyil", "mazhai", "kulir", "kuliru",
                "vaanilai", "வெயில்", "மழை", "குளிர்", "வானிலை"),
    "music": ("music", "song", "songs", "sing", "singing", "paattu", "paatu", "paadu", "paadunga", "பாட்டு", "பாடல்", "இசை",
              "பாடு"),
    "flowers": ("flower", "flowers", "jasmine", "rose", "poo", "malli", "malligai", "மல்லிகை", "மல்லி", "பூக்கள்", "ரோஜா"),
    "story": GENERIC_STORY,
    "good_mood": ("feel good", "feeling good", "feel happy", "feeling happy", "i am happy", "i'm happy", "i am fine",
                  "i'm fine", "i am good", "i'm good", "doing well", "feeling well", "santhosham", "santhoshamaa",
                  "nalla irukken", "nallaa irukken", "nalla irukkaen", "மகிழ்ச்சி", "சந்தோஷம", "நன்றாக இருக்கிறேன்",
                  "நல்லா இருக்கேன்"),
}
_NEGATION = ("not", "no", "illa", "illai", "இல்லை", "இல்ல")


def smalltalk_topic(text: str) -> str | None:
    for k, terms in SMALLTALK_TOPICS.items():
        if _has(text, terms) and not (k == "good_mood" and _has(text, _NEGATION)):
            return k
    return None
RELATION_WORDS = ("son", "daughter", "husband", "wife", "grandson", "granddaughter", "brother", "sister", "family",
                  "magan", "magal", "kanavar", "manaivi", "peran", "pethi", "akka", "anna", "thambi", "thangachi",
                  "மகன்", "மகள்", "கணவர்", "மனைவி", "பேரன்", "பேத்தி", "அக்கா", "அண்ணா", "தம்பி", "தங்கச்சி")
MEDICAL_Q = ("dose", "dosage", "how many tablets", "should i take", "can i take", "stop taking", "side effect", "diagnosis",
             "am i sick", "disease", "doctor said", "eththanai maathirai", "evlo maathirai", "நோய்", "டோஸ்")
GREETING = ("hello", "hi", "vanakkam", "good morning", "good evening", "வணக்கம்", "how are you", "eppadi irukkeenga")
THANKS = ("thank you", "thanks", "nandri", "நன்றி")
WHO_IS = ("who is", "who's", "yaaru", "yaar", "யார்", "யாரு")
WHO_ARE_YOU = ("are you my", "who are you", "neenga yaaru", "nee yaaru", "நீங்க யாரு", "நீ யாரு")


def classify_rules(text: str, *, has_active_reminder: bool, family_mentioned: bool, memory_hits: int) -> IntentResult | None:
    if _has(text, SOS):
        return IntentResult("sos", "rule")
    if _has(text, REPEAT):
        return IntentResult("repeat", "rule")
    if has_active_reminder:
        if _has(text, LATER):
            return IntentResult("reminder_response", "rule", "later")
        if _has(text, UNSURE):
            return IntentResult("reminder_response", "rule", "unsure")
        if _has(text, NO):
            return IntentResult("reminder_response", "rule", "no")
        if _has(text, YES):
            return IntentResult("reminder_response", "rule", "yes")
    if _has(text, WHO_ARE_YOU):
        return IntentResult("smalltalk", "rule", "identity")
    if _has(text, MEDICAL_Q):
        return IntentResult("out_of_scope", "rule", "medical")
    for reason, terms in HELP.items():
        if _has(text, terms) and (reason in ("toilet", "pain", "company") or _has(text, NEED) or len(words(text)) <= 3):
            return IntentResult("help_request", "rule", reason)
    if _has(text, DATE):
        return IntentResult("schedule_question", "rule", "date")
    if _has(text, TIME) and not _has(text, MEDICATION):
        return IntentResult("schedule_question", "rule", "time")
    if _has(text, MEDICATION):
        return IntentResult("medication_question", "rule")
    if _has(text, MEAL_PAST):
        return IntentResult("meal_question", "rule")
    # A feeling or a hesitant answer needs acknowledgment before any family-name lookup.
    # Keep explicit help, medical and reminder requests above this branch.
    if topic := smalltalk_topic(text):
        if topic in ("distress", "uncertain"):
            return IntentResult("smalltalk", "rule", f"topic:{topic}")
    if _has(text, MEMORY) or (memory_hits and not family_mentioned):
        return IntentResult("memory_request", "rule")
    if family_mentioned or _has(text, RELATION_WORDS) or _has(text, WHO_IS):
        return IntentResult("person_question", "rule")
    if _has(text, SCHEDULE):
        return IntentResult("schedule_question", "rule")
    if _has(text, THANKS):
        return IntentResult("smalltalk", "rule", "thanks")
    if _has(text, GREETING):
        return IntentResult("smalltalk", "rule", "greeting")
    return None


LLM_SCHEMA = {
    "type": "object",
    "properties": {"intent": {"type": "string", "enum": [i for i in INTENTS if i not in ("sos", "repeat", "reminder_response")]}},
    "required": ["intent"],
}
LLM_PROMPT_VERSION = "intent-v1"
LLM_SYSTEM = (
    "Classify what an elderly person said to their companion. Choose one intent: "
    "smalltalk (chat, feelings, greetings), memory_request (wants to talk about past events or photos), "
    "person_question (asks about a family member), schedule_question (asks about today's plan, appointments, visits), "
    "medication_question (asks about their medicine), meal_question (asks what they ate), "
    "help_request (needs something now like water or toilet), out_of_scope (anything else, including medical advice). "
    "The person may speak English, Tamil, or Tamil in English letters."
)
FEW_SHOT = [
    ("Naan romba bore-a irukken", "smalltalk"),
    ("Engal oor kovil pathi pesalaama", "memory_request"),
    ("எனக்கு டாக்டர் அப்பாயின்ட்மென்ட் எப்போ?", "schedule_question"),
    ("Who will come to see me?", "schedule_question"),
    ("What is the capital of France?", "out_of_scope"),
]


FOOD = ("eat", "ate", "eaten", "food", "breakfast", "lunch", "dinner", "tiffin", "meal", "meals", "saapdu", "saapadu",
        "saapten", "saapteena", "சாப்பி", "சாப்பாடு", "உணவு")
WHEN = ("today", "tomorrow", "tonight", "innaikku", "inniku", "naalaikku", "இன்று", "இன்னைக்கு", "நாளை")


def accept_llm_intent(intent: str, text: str, *, family_mentioned: bool) -> str:
    """The small model over-picks facts intents for casual remarks; keep one only when the words support it."""
    cues = {
        "person_question": RELATION_WORDS + WHO_IS,
        "meal_question": FOOD + MEAL_PAST,
        "medication_question": MEDICATION,
        "schedule_question": SCHEDULE + DATE + TIME + WHEN,
        "memory_request": MEMORY,
    }.get(intent)
    if cues is None or _has(text, cues) or (intent == "person_question" and family_mentioned):
        return intent
    return "smalltalk"


def llm_messages(text: str) -> list[dict[str, str]]:
    msgs = [{"role": "system", "content": LLM_SYSTEM}]
    for u, i in FEW_SHOT:
        msgs += [{"role": "user", "content": u}, {"role": "assistant", "content": f'{{"intent": "{i}"}}'}]
    msgs.append({"role": "user", "content": text})
    return msgs


def parse_llm(raw: str) -> str | None:
    m = re.search(r'"intent"\s*:\s*"([a-z_]+)"', raw)
    if m and m.group(1) in LLM_SCHEMA["properties"]["intent"]["enum"]:  # type: ignore[index]
        return m.group(1)
    return None
