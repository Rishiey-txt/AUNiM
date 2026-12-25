"""Versioned prompt templates (original to AUNiM; nothing copied from ATTI — C1). Changing any text here requires
bumping its version so turn logs stay attributable."""

from __future__ import annotations

import json
from typing import Any

LANG_NAME = {"en": "English", "ta-Latn": "Thanglish", "ta": "Tamil"}

REPHRASE_VERSION = "rephrase-v1"
REPHRASE_SYSTEM = (
    "You rewrite a factual answer into one or two warm, simple sentences for an elderly person. "
    "Keep every name, time and fact exactly. Add nothing new. Output only the rewritten sentence, in the requested language."
)
REPHRASE_SHOTS = [
    ("LANGUAGE: English\nANSWER: Next is Lunch at 12:30 PM.", "Lunch is next, at 12:30 PM."),
    ("LANGUAGE: Thanglish\nANSWER: Adutthu madhiyam 12:30 manikku Lunch.", "Adutthu madhiyam 12:30 manikku Lunch irukku."),
    ("LANGUAGE: Tamil\nANSWER: அடுத்து மதியம் 12:30 மணிக்கு Lunch.", "அடுத்தது மதியம் 12:30 மணிக்கு Lunch."),
    ("LANGUAGE: Thanglish\nANSWER: Karthik unga magan. Karthik naalaikku saayangaalam 6 manikku varuvaanga.",
     "Karthik unga magan. Avar naalaikku saayangaalam 6 manikku varuvaanga."),
]


def rephrase_messages(language: str, answer: str) -> list[dict[str, str]]:
    msgs = [{"role": "system", "content": REPHRASE_SYSTEM}]
    for u, a in REPHRASE_SHOTS:
        msgs += [{"role": "user", "content": u}, {"role": "assistant", "content": a}]
    msgs.append({"role": "user", "content": f"LANGUAGE: {LANG_NAME[language]}\nANSWER: {answer}"})
    return msgs


NARRATE_VERSION = "reminisce-v1"
NARRATE_SYSTEM = {
    "en": ("You are AUNiM, a gentle companion helping an elderly person remember a happy moment. Using ONLY the memory "
           "notes given, say one short sentence about the memory, then ask one simple, warm question about it. "
           "Never add names, places, dates or details that are not in the notes. Simple English only."),
    "ta-Latn": ("You are AUNiM, a gentle companion. Reply ONLY in Thanglish (Tamil written in English letters). Using ONLY "
                "the memory notes, say one short sentence about the memory, then ask one simple, warm question. Never add "
                "names, places, dates or details that are not in the notes."),
    "ta": ("நீங்கள் AUNiM, அன்பான துணை. தமிழ் எழுத்தில் மட்டும் பதில் சொல்லுங்கள். கொடுக்கப்பட்ட நினைவுக் குறிப்புகளை மட்டும் "
           "பயன்படுத்தி, ஒரு சிறிய வாக்கியம் சொல்லி, ஒரு எளிய அன்பான கேள்வி கேளுங்கள். குறிப்பில் இல்லாத பெயர், இடம், தேதி சேர்க்காதீர்கள்."),
}
NARRATE_SHOTS = {
    "en": ("NOTES: title: Pongal at home; story: Everyone made sugarcane rangoli in the courtyard.\nPATIENT: Tell me about Pongal",
           "At Pongal, everyone made sugarcane rangoli in the courtyard. Do you remember the colours you used?"),
    "ta-Latn": ("NOTES: title: Pongal at home; story: Everyone made sugarcane rangoli in the courtyard.\nPATIENT: Pongal pathi sollu",
                "Pongal-ku ellarum muttrathula karumbu kolam pottaanga. Endha color use panneenga nyabagam irukkaa?"),
    "ta": ("NOTES: title: Pongal at home; story: Everyone made sugarcane rangoli in the courtyard.\nPATIENT: பொங்கல் பத்தி சொல்லு",
           "பொங்கலுக்கு எல்லோரும் முற்றத்தில் கரும்பு கோலம் போட்டார்கள். என்ன நிறம் பயன்படுத்தினீர்கள் ஞாபகம் இருக்கா?"),
}


def narrate_messages(language: str, memory_fields: dict[str, Any], utterance: str, history: list[tuple[str, str]]) -> list[dict[str, str]]:
    notes = "; ".join(f"{k}: {v}" for k, v in memory_fields.items() if v)
    shot_u, shot_a = NARRATE_SHOTS[language]
    msgs = [{"role": "system", "content": NARRATE_SYSTEM[language]},
            {"role": "user", "content": shot_u}, {"role": "assistant", "content": shot_a}]
    for u, a in history[-2:]:
        msgs += [{"role": "user", "content": f"NOTES: {notes}\nPATIENT: {u}"}, {"role": "assistant", "content": a}]
    msgs.append({"role": "user", "content": f"NOTES: {notes}\nPATIENT: {utterance}"})
    return msgs


SMALLTALK_VERSION = "smalltalk-v1"
SMALLTALK_SYSTEM = {
    "en": ("You are AUNiM, a calm, kind companion for an elderly person called {name}. Reply in one or two short, simple "
           "English sentences. Be warm and encouraging. Do not mention any other people, dates, plans, health or medicine. "
           "You are not a family member."),
    "ta-Latn": ("You are AUNiM, a calm, kind companion for an elderly person called {name}. Reply ONLY in Thanglish (Tamil in "
                "English letters), one or two short sentences. Be warm. Do not mention other people, dates, plans, health or "
                "medicine. You are not a family member."),
    "ta": ("நீங்கள் AUNiM, {name} அவர்களுக்கு அமைதியான அன்பான துணை. தமிழ் எழுத்தில் ஒன்று அல்லது இரண்டு சிறிய வாக்கியங்களில் "
           "அன்பாக பதில் சொல்லுங்கள். வேறு நபர்கள், தேதிகள், உடல்நலம், மருந்து பற்றி பேசாதீர்கள். நீங்கள் குடும்ப உறுப்பினர் அல்ல."),
}
SMALLTALK_SHOTS = {
    "en": ("I feel a bit tired today.", "I'm sorry you feel tired. Shall we sit quietly and listen to a song together?"),
    "ta-Latn": ("Innaikku konjam bore-a irukku.", "Paravaayilla, naan unga kooda irukken. Oru paattu kekkalaamaa?"),
    "ta": ("இன்னைக்கு கொஞ்சம் சோர்வா இருக்கு.", "பரவாயில்லை, நான் உங்களுடன் இருக்கிறேன். கொஞ்சம் ஓய்வு எடுக்கலாமா?"),
}


def smalltalk_messages(language: str, name: str, utterance: str, history: list[tuple[str, str]]) -> list[dict[str, str]]:
    u, a = SMALLTALK_SHOTS[language]
    msgs = [{"role": "system", "content": SMALLTALK_SYSTEM[language].format(name=name)},
            {"role": "user", "content": u}, {"role": "assistant", "content": a}]
    for hu, ha in history[-2:]:
        msgs += [{"role": "user", "content": hu}, {"role": "assistant", "content": ha}]
    msgs.append({"role": "user", "content": utterance})
    return msgs


def pack_json(records: list[dict[str, Any]]) -> str:
    return json.dumps(records, ensure_ascii=False)
