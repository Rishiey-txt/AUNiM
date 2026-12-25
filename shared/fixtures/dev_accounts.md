# Local development accounts

Test-only credentials for a local backend (`http://localhost:8000`). Never use these anywhere else.

| Role | Email | Password |
|---|---|---|
| Caregiver (admin of fixture patient Kamala) | karthik.demo@example.com | Aunim-Dev-7421 |

Patient devices have no password: pair them with a code from *Devices → Pair a device*.
The fixture patient's settings PIN is in `kamala.json` (`settings_pin`).

Recreate the fixture on a fresh database:

```bash
cd backend && .venv/bin/python -m aunim.seed --email karthik.demo@example.com --password Aunim-Dev-7421
```
