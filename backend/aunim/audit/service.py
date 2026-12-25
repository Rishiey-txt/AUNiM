from __future__ import annotations

from typing import Any

from sqlalchemy.orm import Session

from aunim.audit.models import AuditLog, ChangeLog
from aunim.core.clock import utcnow


def audit(
    db: Session,
    *,
    actor_id: str | None,
    actor_kind: str,
    patient_id: str | None,
    action: str,
    target_type: str,
    target_id: str | None,
    diff: dict[str, Any] | None = None,
) -> None:
    db.add(
        AuditLog(
            actor_id=actor_id,
            actor_kind=actor_kind,
            patient_id=patient_id,
            action=action,
            target_type=target_type,
            target_id=target_id,
            diff=diff or {},
        )
    )


def record_change(db: Session, patient_id: str, entity: str, entity_id: str, op: str = "upsert") -> None:
    db.add(ChangeLog(patient_id=patient_id, entity=entity, entity_id=entity_id, op=op, at=utcnow()))


def diff_fields(before: dict[str, Any], after: dict[str, Any]) -> dict[str, Any]:
    return {k: {"from": before.get(k), "to": v} for k, v in after.items() if before.get(k) != v}
