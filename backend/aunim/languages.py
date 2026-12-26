"""Conversation languages shared by API validation and speech adapters."""
LANGUAGES = {
    "bn": ("Bengali", "bn-IN"),
    "gu": ("Gujarati", "gu-IN"),
    "hi": ("Hindi", "hi-IN"),
    "kn": ("Kannada", "kn-IN"),
    "ml": ("Malayalam", "ml-IN"),
    "mr": ("Marathi", "mr-IN"),
    "od": ("Odia", "od-IN"),
    "pa": ("Punjabi", "pa-IN"),
    "ta": ("Tamil", "ta-IN"),
    "te": ("Telugu", "te-IN"),
    "en": ("English", "en-IN"),
}
CONVERSATION_LANGUAGES = set(LANGUAGES) | {"ta-Latn"}
