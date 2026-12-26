import pytest
from pydantic import ValidationError

from aunim.auth.router import MeUpdate, RegisterIn
from aunim.family.router import FamilyIn, FamilyPatch
from aunim.patients.router import PatientIn, PatientPatch


@pytest.mark.parametrize("schema, required", [
    (RegisterIn, {"email": "caregiver@example.com", "password": "test-password", "display_name": "Caregiver"}),
    (MeUpdate, {}),
    (FamilyIn, {"name": "Meena", "relationship": "daughter"}),
    (FamilyPatch, {}),
])
def test_phone_validation(schema, required):
    assert schema(**required, phone="+91 98765-43210").phone == "+919876543210"
    assert schema(**required, phone=None).phone is None
    assert schema(**required, phone="").phone == ""
    for invalid in ("123", "1234567 ext 8", "+0123456789", "9999999999999999"):
        with pytest.raises(ValidationError):
            schema(**required, phone=invalid)


@pytest.mark.parametrize("schema, required", [
    (PatientIn, {"display_name": "Patient"}),
    (PatientPatch, {}),
])
def test_birth_date_and_year_validation(schema, required):
    assert schema(**required, date_of_birth="2000-02-29").date_of_birth == "2000-02-29"
    assert schema(**required, date_of_birth=None).date_of_birth is None
    for invalid in ("1950-02-29", "1950-04-31", "1899-12-31", "2999-01-01"):
        with pytest.raises(ValidationError):
            schema(**required, date_of_birth=invalid)
    with pytest.raises(ValidationError):
        schema(**required, birth_year=2999)
