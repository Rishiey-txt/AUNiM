"""Load the fictional fixture patient "Kamala, 78, Coimbatore" (T0.5) through the public API, as a caregiver would.

    python -m aunim.seed --email you@example.com --password ... [--server http://localhost:8000]

Creates the caregiver account if it does not exist. All people, stories and schedules are invented; no real personal
data. Fixture content lives in shared/fixtures/kamala.json.
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import httpx

FIXTURE = Path(__file__).resolve().parents[2] / "shared" / "fixtures" / "kamala.json"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--server", default="http://localhost:8000")
    ap.add_argument("--email", required=True)
    ap.add_argument("--password", required=True)
    ap.add_argument("--name", default="Karthik")
    args = ap.parse_args()
    fx = json.loads(FIXTURE.read_text())
    c = httpx.Client(base_url=args.server, timeout=60)

    r = c.post("/v1/auth/login", json={"email": args.email, "password": args.password})
    if r.status_code != 200:
        r = c.post("/v1/auth/register", json={"email": args.email, "password": args.password, "display_name": args.name})
        r.raise_for_status()
    h = {"Authorization": f"Bearer {r.json()['access_token']}"}

    patients = c.get("/v1/patients", headers=h).json()
    patient = next((p for p in patients if p["display_name"] == fx["patient"]["display_name"]), None)
    if patient is None:
        patient = c.post("/v1/patients", json=fx["patient"], headers=h).json()
    pid = patient["id"]
    base = f"/v1/patients/{pid}"
    tz = ZoneInfo(patient["timezone"])
    today = datetime.now(tz).date()

    existing = {f["name"] for f in c.get(f"{base}/family-members", headers=h).json()}
    family = {}
    for f in fx["family"]:
        if f["name"] not in existing:
            c.post(f"{base}/family-members", json=f, headers=h).raise_for_status()
    for f in c.get(f"{base}/family-members", headers=h).json():
        family[f["name"]] = f["id"]

    titles = {m["title"] for m in c.get(f"{base}/memories", headers=h).json()}
    for m in fx["memories"]:
        if m["title"] in titles:
            continue
        body = {**m, "people_ids": [family[n] for n in m.pop("people", []) if n in family]}
        c.post(f"{base}/memories", json=body, headers=h).raise_for_status()

    meds = {m["name"] for m in c.get(f"{base}/medications", headers=h).json()}
    for m in fx["medications"]:
        if m["name"] not in meds:
            c.post(f"{base}/medications", json=m, headers=h).raise_for_status()

    routines = {r["name"] for r in c.get(f"{base}/routines", headers=h).json()}
    for r in fx["routines"]:
        if r["name"] not in routines:
            c.post(f"{base}/routines", json=r, headers=h).raise_for_status()

    events = {e["title"] for e in c.get(f"{base}/calendar-events", headers=h).json()}
    for e in fx["events"]:
        if e["title"] in events:
            continue
        day = today + timedelta(days=e.pop("days_from_today", 0))
        body = {**e, "starts_at_local": f"{day.isoformat()}T{e.pop('time')}"}
        if body.get("family"):
            body["family_member_id"] = family.get(body.pop("family"))
        c.post(f"{base}/calendar-events", json=body, headers=h).raise_for_status()

    if not patient.get("has_settings_pin") and fx.get("settings_pin"):
        c.put(f"{base}/settings-pin", json={"pin": fx["settings_pin"]}, headers=h)

    sys.stdout.write(f"Seeded fixture patient {pid}.\n")  # id only: no names on stdout (INV-13)


if __name__ == "__main__":
    main()
