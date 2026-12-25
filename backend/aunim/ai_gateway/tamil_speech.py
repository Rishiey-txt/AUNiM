"""Prepare Tamil reply text for Sarvam's Bulbul voice, which reads only Tamil script.

* Digits inside Tamil text are spelled out as Tamil words ("காலை 8 மணிக்கு" -> "காலை எட்டு மணிக்கு", "5:30" -> "ஐந்தரை").
* Latin-script runs (medicine names, "BP Tablet", "5 mg") are left exactly as written and spoken by the device's
  English voice, so caregiver-entered medicine details are never reshaped (INV-02).
"""

from __future__ import annotations

import re

_UNITS = ["", "ஒன்று", "இரண்டு", "மூன்று", "நான்கு", "ஐந்து", "ஆறு", "ஏழு", "எட்டு", "ஒன்பது", "பத்து", "பதினொன்று",
          "பன்னிரண்டு", "பதிமூன்று", "பதினான்கு", "பதினைந்து", "பதினாறு", "பதினேழு", "பதினெட்டு", "பத்தொன்பது"]
_TENS = {2: ("இருபது", "இருபத்து"), 3: ("முப்பது", "முப்பத்து"), 4: ("நாற்பது", "நாற்பத்து"), 5: ("ஐம்பது", "ஐம்பத்து"),
         6: ("அறுபது", "அறுபத்து"), 7: ("எழுபது", "எழுபத்து"), 8: ("எண்பது", "எண்பத்து"), 9: ("தொண்ணூறு", "தொண்ணூற்று")}
_HUNDREDS = {1: ("நூறு", "நூற்று"), 2: ("இருநூறு", "இருநூற்று"), 3: ("முந்நூறு", "முந்நூற்று"), 4: ("நானூறு", "நானூற்று"),
             5: ("ஐநூறு", "ஐநூற்று"), 6: ("அறுநூறு", "அறுநூற்று"), 7: ("எழுநூறு", "எழுநூற்று"), 8: ("எண்ணூறு", "எண்ணூற்று"),
             9: ("தொள்ளாயிரம்", "தொள்ளாயிரத்து")}
_VOWEL_SIGN = {"அ": "", "ஆ": "ா", "இ": "ி", "ஈ": "ீ", "உ": "ு", "ஊ": "ூ", "எ": "ெ", "ஏ": "ே", "ஐ": "ை", "ஒ": "ொ", "ஓ": "ோ"}


def _join(prefix: str, word: str) -> str:
    """Sandhi for a prefix ending in "-ு" followed by a vowel-initial word: இருபத்து + ஒன்று -> இருபத்தொன்று."""
    if word and word[0] in _VOWEL_SIGN and prefix.endswith("ு"):
        return prefix[:-1] + _VOWEL_SIGN[word[0]] + word[1:]
    return prefix + word


def number_words(n: int) -> str:
    if n == 0:
        return "பூஜ்ஜியம்"
    if n >= 10000:
        return " ".join(number_words(int(d)) for d in str(n))  # long numbers are read digit by digit
    parts: list[str] = []
    th, n = divmod(n, 1000)
    hu, n = divmod(n, 100)
    if th:
        parts.append(("ஆயிரம்" if th == 1 else _join(number_words(th), "ஆயிரம்")) if not (hu or n)
                     else ("ஆயிரத்து" if th == 1 else _join(number_words(th), "ஆயிரத்து")))
    if hu:
        parts.append(_HUNDREDS[hu][1 if n else 0])
    if n:
        if n < 20:
            parts.append(_UNITS[n])
        else:
            t, u = divmod(n, 10)
            parts.append(_join(_TENS[t][1], _UNITS[u]) if u else _TENS[t][0])
    return " ".join(parts)


def _time_words(h: int, m: int) -> str:
    hw = number_words(h)
    if m == 0:
        return hw
    if m == 30:
        return _join(hw, "அரை")  # ஐந்து + அரை -> ஐந்தரை
    return f"{hw} {number_words(m)}"


_TIME = re.compile(r"\b(\d{1,2}):(\d{2})\b")
_NUM = re.compile(r"\d+")
_TAMIL = re.compile(r"[஀-௿]")
_LATIN = re.compile(r"[A-Za-z]")


def spell_numbers(text: str) -> str:
    text = _TIME.sub(lambda mo: _time_words(int(mo.group(1)), int(mo.group(2))), text)
    return _NUM.sub(lambda mo: number_words(int(mo.group(0))), text)


def split_runs(text: str) -> list[tuple[str, str]]:
    """Split into ("ta" | "en", text) runs by script. Digits/punctuation directly before an English word, or between two
    English words, stay with the English run ("1 tablet", "Amlodipine 5 mg"); elsewhere they belong to the Tamil run."""
    toks = text.split()
    kinds: list[str | None] = ["ta" if _TAMIL.search(t) else "en" if _LATIN.search(t) else None for t in toks]
    for i, k in enumerate(kinds):
        if k is None:
            prev = next((kinds[j] for j in range(i - 1, -1, -1) if kinds[j]), None)
            nxt = next((kinds[j] for j in range(i + 1, len(kinds)) if kinds[j]), None)
            right_before_en = i + 1 < len(kinds) and kinds[i + 1] == "en"
            kinds[i] = "en" if right_before_en or (prev in ("en", None) and nxt in ("en", None)) else "ta"
    runs: list[tuple[str, str]] = []
    for tok, kind in zip(toks, kinds, strict=True):
        assert kind
        if runs and runs[-1][0] == kind:
            runs[-1] = (kind, f"{runs[-1][1]} {tok}")
        else:
            runs.append((kind, tok))
    return runs
