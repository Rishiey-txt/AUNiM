"""Script detection, language identification (ta / en / ta-Latn), Tamil<->Latin phonetic keys for name matching,
and the script validator behind INV-04."""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass

TAMIL_START, TAMIL_END = 0x0B80, 0x0BFF

# Common romanised-Tamil (Thanglish) words. Used only to tell Thanglish from English in Latin-script text.
THANGLISH_WORDS = frozenset(
    """
    enakku enaku unakku ungalukku naan nan nee neenga neengal avan aval avanga avar avaru ivanga enna yenna eppo
    eppadi epdi enga engey yaaru yar yaar ethu edhu idhu adhu inga anga illa illai illaya irukku iruku irukka irukkenga
    irukkeenga irukkingala venum vendam vandhu vanthu varuva varuvaanga varuvanga varum vaa vanga vaanga poi po ponga
    pogalaam saapadu sapadu saapaadu saapten sapten saapitten saapitiya saapteengala thanni thaneer kudi kudikka
    maathirai mathirai marundhu marunthu tablet-a sollu sollunga solunga paaru paarunga kelu kelunga theriyum theriyadhu
    theriyala nalla nallaa nalladhu romba konjam innaikku inniki indru naalaikku nethu neththu kaalaila kaalai madhiyam
    saayangaalam iravu raathiri amma appa paati thaatha thatha akka anna thambi thangachi magan magal maganu
    paiyan ponnu peran pethi kalyanam kalyaanam nyabagam gnabagam niyabagam kovil koil veedu oor ooru paattu
    sari seri aamaa aama aamam illaiye konjam aprom apram appuram udhavi uthavi kaapathunga kapathunga vali valikkudhu
    thookam thookkam pasikudhu pasikkudhu kulir mani manikku neram nimisham vanakkam nandri pathi patthi pesu pesalaam
    kekkanum sollanum pannu pannunga panna ennoda unnoda ungaloda yaaroda varala vandhaanga vandhaa ponaanga
    """.split()
)
ENGLISH_HINTS = frozenset(
    "the a an is are am was were what when where who why how do does did i you me my your he she it we they "
    "today tomorrow yesterday time please tell about remember play medicine tablet lunch dinner breakfast eat ate "
    "coming come going help water want need can could would will this that there here yes no okay ok".split()
)

_TA_VOWELS = {"அ": "a", "ஆ": "aa", "இ": "i", "ஈ": "ii", "உ": "u", "ஊ": "uu", "எ": "e", "ஏ": "ee", "ஐ": "ai",
              "ஒ": "o", "ஓ": "oo", "ஔ": "au", "ஃ": "h"}
_TA_CONS = {"க": "k", "ங": "ng", "ச": "s", "ஞ": "nj", "ட": "d", "ண": "n", "த": "th", "ந": "n", "ப": "p", "ம": "m",
            "ய": "y", "ர": "r", "ல": "l", "வ": "v", "ழ": "zh", "ள": "l", "ற": "r", "ன": "n", "ஜ": "j", "ஷ": "sh",
            "ஸ": "s", "ஹ": "h"}
_TA_SIGNS = {"ா": "aa", "ி": "i", "ீ": "ii", "ு": "u", "ூ": "uu", "ெ": "e", "ே": "ee", "ை": "ai", "ொ": "o",
             "ோ": "oo", "ௌ": "au"}
_VIRAMA = "்"

_WORD = re.compile(r"[஀-௿]+|[A-Za-z]+(?:'[A-Za-z]+)?")


def is_tamil_char(ch: str) -> bool:
    return TAMIL_START <= ord(ch) <= TAMIL_END


def script_of(text: str) -> str:
    """Return 'Taml', 'Latn', 'Mixed' or 'None' by Unicode block."""
    ta = sum(1 for c in text if is_tamil_char(c))
    la = sum(1 for c in text if c.isascii() and c.isalpha())
    if ta == 0 and la == 0:
        return "None"
    if ta and la:
        return "Mixed" if min(ta, la) / max(ta, la) > 0.15 else ("Taml" if ta > la else "Latn")
    return "Taml" if ta else "Latn"


def words(text: str) -> list[str]:
    return _WORD.findall(text)


COMMON_ENGLISH = frozenset(
    """
    about above after again all also always am an and any are as ask at away back be because been before being below
    best better big both bring but buy by call came can come could day days did do does doing done down each eat
    even every family feel feeling fine first for from get give go going good got great had has have he her here him his
    home house how if in into is it its just keep know last left let like little live long look love made make many may
    me more morning most much must my name need never new next nice night no not now of off old on once one only or
    other our out over people play please put read remember right said same say see she should show sit sleep so some
    something sometimes song soon sorry still story sure take talk tell than thank that the their them then there these
    they thing think this those time to today together told tomorrow too took try two up us very visit wait walk want was
    water way we well went were what when where which while who why will wish with without word work would yes yesterday
    you your yours afternoon evening lunch dinner breakfast medicine tablet photo photos wedding daughter son husband
    wife friend friends temple school happy music color colours colour remember remembered married married beautiful
    everyone together festival cooked cooking food help lonely tired again little garden flowers
    """.split()
)
_TA_SHAPE = re.compile(r"(aa|ee|oo|zh|dh|kk|tt|pp|ng[aiu]|nj|ttu|kku|chu|lu$|ru$|nga$|um$|aal$|kitta|odu|oda|gal$|aanga|eenga|anga$)")


def _looks_tamil_suffix(tok: str) -> bool:
    return len(tok) > 4 and tok not in ENGLISH_HINTS and tok not in COMMON_ENGLISH and tok.endswith(
        ("ukku", "kku", "nga", "unga", "anga", "aanga", "ala", "ttu", "chu", "dhu", "kudhu", "radhu", "venum", "illa")
    )


def _tamilish(tok: str) -> bool:
    if tok in THANGLISH_WORDS or _looks_tamil_suffix(tok):
        return True
    return len(tok) > 3 and tok not in COMMON_ENGLISH and tok[-1] in "aiuo" and bool(_TA_SHAPE.search(tok))


def thanglish_ratio(text: str) -> float:
    toks = []
    for w in words(text):
        if not w.isascii():
            continue
        low = w.lower()
        # Skip proper nouns (names, places): capitalised and not a known Tamil/English function word.
        if w[0].isupper() and low not in THANGLISH_WORDS and low not in COMMON_ENGLISH and low not in ENGLISH_HINTS:
            continue
        toks.append(low)
    if not toks:
        return 0.0
    ta = sum(1 for t in toks if _tamilish(t))
    en = sum(1 for t in toks if not _tamilish(t) and (t in COMMON_ENGLISH or t in ENGLISH_HINTS))
    if ta + en == 0:
        return 0.0
    return ta / (ta + en)


def detect_language(text: str) -> str:
    """Identify ta (Tamil script), ta-Latn (Thanglish / code-mixed Latin) or en.

    A substantial mix of both scripts ("Mixed") is itself the signature of Thanglish speech transcribed by a
    code-mix-aware STT engine, which can render some words in Tamil script and others in Latin even for one
    turn: it is reported as ta-Latn, not ta, so the reply mirrors the patient's actual Thanglish choice instead
    of silently switching their companion to Tamil script."""
    s = script_of(text)
    if s == "Taml":
        return "ta"
    if s == "Mixed":
        return "ta-Latn"
    if s == "None":
        return "en"
    return "ta-Latn" if thanglish_ratio(text) >= 0.34 else "en"


def tamil_to_latin(text: str) -> str:
    """Rough phonetic transliteration of Tamil script into Latin (for matching, not display)."""
    out: list[str] = []
    chars = list(unicodedata.normalize("NFC", text))
    i = 0
    while i < len(chars):
        c = chars[i]
        if c in _TA_VOWELS:
            out.append(_TA_VOWELS[c])
        elif c in _TA_CONS:
            base = _TA_CONS[c]
            nxt = chars[i + 1] if i + 1 < len(chars) else ""
            if nxt == _VIRAMA:
                out.append(base)
                i += 1
            elif nxt in _TA_SIGNS:
                out.append(base + _TA_SIGNS[nxt])
                i += 1
            else:
                out.append(base + "a")
        elif c in _TA_SIGNS or c == _VIRAMA:
            pass
        else:
            out.append(c)
        i += 1
    return "".join(out)


def phonetic_key(text: str) -> str:
    """Script-independent key so 'Meena', 'meenaa' and 'மீனா' compare equal."""
    s = tamil_to_latin(text) if any(is_tamil_char(c) for c in text) else text
    s = s.lower()
    s = re.sub(r"[^a-z]", "", s)
    for a, b in (("zh", "l"), ("th", "t"), ("dh", "t"), ("ch", "s"), ("sh", "s"), ("ph", "p"), ("bh", "p"),
                 ("kh", "k"), ("gh", "k"), ("ee", "i"), ("ii", "i"), ("aa", "a"), ("oo", "u"), ("uu", "u"),
                 ("w", "v"), ("b", "p"), ("g", "k"), ("d", "t"), ("c", "k"), ("q", "k"), ("z", "s"), ("x", "ks")):
        s = s.replace(a, b)
    s = re.sub(r"(.)\1+", r"\1", s)  # collapse doubled letters
    s = re.sub(r"h", "", s)
    s = re.sub(r"(?<=[a-z])y(?=[aeiou])", "", s) if len(s) > 4 else s
    return s.rstrip("a") if len(s) > 3 else s


def _edit_distance(a: str, b: str) -> int:
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]


def names_match(candidate: str, name: str) -> bool:
    a, b = phonetic_key(candidate), phonetic_key(name)
    if not a or not b:
        return False
    if a == b:
        return True
    if min(len(a), len(b)) >= 4 and _edit_distance(a, b) <= 1:
        return True
    # Tamil inserts epenthetic vowels into clusters (Priya -> பிரியா "piriya"): compare consonant skeletons.
    ska, skb = re.sub(r"[aeiou]", "", a), re.sub(r"[aeiou]", "", b)
    return len(ska) >= 2 and ska == skb and a[0] == b[0] and _edit_distance(a, b) <= 1 and a[-1] == b[-1]


def text_mentions(text: str, name: str) -> bool:
    """True if any word or two-word window of `text` matches `name` phonetically (with Tamil case suffixes stripped)."""
    toks = words(text)
    target_parts = len(words(name)) or 1
    for n in {1, target_parts}:
        for i in range(len(toks) - n + 1):
            chunk = " ".join(toks[i : i + n])
            for variant in _suffix_variants(chunk):
                if names_match(variant, name):
                    return True
    return False


_LATN_SUFFIXES = ("voda", "vukku", "vode", "vin", "vai", "vum", "yoda", "yukku", "yai", "oda", "ode", "ukku", "kku", "kitta", "ai", "a", "ku", "um", "ey", "e", "in", "'s", "s")
_TA_SUFFIXES = ("வுக்கு", "க்கு", "ுக்கு", "ோட", "ின்", "ை", "ும்", "ா", "வ")


def _suffix_variants(word: str) -> list[str]:
    out = [word]
    for suf in _TA_SUFFIXES + _LATN_SUFFIXES:
        if word.endswith(suf) and len(word) - len(suf) >= 3:
            out.append(word[: -len(suf)])
    return out


@dataclass(frozen=True)
class ScriptCheck:
    ok: bool
    reason: str | None = None


# Allowed: Tamil block, Basic Latin, Latin-1 punctuation/symbols, general punctuation, digits, whitespace, emoji-free.
def check_script(text: str) -> ScriptCheck:
    for ch in text:
        cp = ord(ch)
        if 0x0900 <= cp <= 0x0D7F or ch in "‌‍" or cp < 0x80 or 0xA0 <= cp <= 0xBF or 0x2010 <= cp <= 0x2027 or ch in "‌‍₹×":
            continue
        name = unicodedata.name(ch, "UNKNOWN")
        return ScriptCheck(False, f"disallowed character U+{cp:04X} {name}")
    return ScriptCheck(True)


def check_language(text: str, expected: str) -> ScriptCheck:
    """INV-04: only Tamil, English or Thanglish. Also checks the reply matches the expected language family."""
    sc = check_script(text)
    if not sc.ok:
        return sc
    blocks = {"bn": (0x0980, 0x09FF), "gu": (0x0A80, 0x0AFF), "hi": (0x0900, 0x097F),
              "kn": (0x0C80, 0x0CFF), "ml": (0x0D00, 0x0D7F), "mr": (0x0900, 0x097F),
              "od": (0x0B00, 0x0B7F), "pa": (0x0A00, 0x0A7F), "ta": (0x0B80, 0x0BFF),
              "te": (0x0C00, 0x0C7F)}
    allowed = blocks.get(expected)
    for ch in text:
        if 0x0900 <= ord(ch) <= 0x0D7F and not (allowed and allowed[0] <= ord(ch) <= allowed[1]):
            return ScriptCheck(False, "unexpected script")
    s = script_of(text)
    if expected == "ta" and s == "Latn" and thanglish_ratio(text) < 0.34 and len(words(text)) > 3:
        return ScriptCheck(False, "expected Tamil script")
    n_words = len(words(text))
    if expected == "en" and (s == "Taml" or (n_words > 3 and thanglish_ratio(text) >= 0.3)):
        return ScriptCheck(False, "expected English")
    if expected == "ta-Latn" and (any(is_tamil_char(c) for c in text) or (n_words > 4 and thanglish_ratio(text) < 0.15)):
        return ScriptCheck(False, "expected Thanglish (Latin script)")
    return ScriptCheck(True)
