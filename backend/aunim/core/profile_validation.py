"""Validation for optional patient and contact details."""

import re
from datetime import date
from typing import Annotated

from pydantic import AfterValidator, Field

from aunim.core.clock import utcnow


def _validate_phone(value: str) -> str:
    value = value.strip()
    if not value:
        return ""
    compact = re.sub(r"[ ().-]", "", value)
    if not re.fullmatch(r"(?:[0-9]{7,15}|\+[1-9][0-9]{6,14})", compact):
        raise ValueError("Enter a phone number with 7–15 digits and an optional country code")
    return compact


def _validate_birth_date(value: str) -> str:
    try:
        birth_date = date.fromisoformat(value)
    except ValueError as exc:
        raise ValueError("Enter a real date in YYYY-MM-DD format") from exc
    if birth_date < date(1900, 1, 1) or birth_date > utcnow().date():
        raise ValueError("Date of birth must be between 1900-01-01 and today")
    return value


def _validate_birth_year(value: int) -> int:
    if value > utcnow().year:
        raise ValueError("Birth year cannot be in the future")
    return value


PhoneNumber = Annotated[str, Field(max_length=32), AfterValidator(_validate_phone)]
BirthDate = Annotated[str, Field(pattern=r"^\d{4}-\d{2}-\d{2}$"), AfterValidator(_validate_birth_date)]
BirthYear = Annotated[int, Field(ge=1900), AfterValidator(_validate_birth_year)]
