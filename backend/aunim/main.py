"""AUNiM v2 backend entrypoint."""

from __future__ import annotations

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from sqlalchemy import text

from aunim.activity import models as _activity_models  # noqa: F401 - register tables
from aunim.activity.router import router as activity_router
from aunim.audit import models as _audit_models  # noqa: F401
from aunim.auth.router import router as auth_router
from aunim.conversation.router import router as conversation_router
from aunim.core.config import get_settings
from aunim.core.db import Base, get_engine, session_factory
from aunim.core.errors import install_error_handlers
from aunim.core.logging import configure_logging
from aunim.devices.router import router as devices_router
from aunim.family.router import router as family_router
from aunim.media.router import router as media_router
from aunim.memories.router import router as memories_router
from aunim.notifications.router import router as notifications_router
from aunim.patients.router import router as patients_router
from aunim.scheduling.router import router as scheduling_router
from aunim.sos.router import router as sos_router
from aunim.sync.router import router as sync_router
from aunim.system import service as system_service
from aunim.system.router import router as system_router
from aunim.worker.runner import WorkerThread


def init_db() -> None:
    """Apply Alembic migrations (creates the schema on a fresh database)."""
    from alembic.config import Config

    from alembic import command

    backend = Path(__file__).resolve().parents[1]
    cfg = Config(str(backend / "alembic.ini"))
    cfg.set_main_option("script_location", str(backend / "alembic"))
    cfg.set_main_option("sqlalchemy.url", get_settings().database_url)
    command.upgrade(cfg, "head")


def create_tables_for_tests() -> None:
    Base.metadata.create_all(get_engine())


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    configure_logging()
    init_db()
    with session_factory()() as db:
        system_service.load_into_runtime(db)
    worker = WorkerThread() if get_settings().run_worker_in_process else None
    if worker:
        worker.start()
    yield
    if worker:
        worker.stop()


def create_app(*, with_lifespan: bool = True) -> FastAPI:
    s = get_settings()
    from aunim.conversation.memory import router as conversation_memory_router
    app = FastAPI(title="AUNiM v2", version="2.0.0", lifespan=lifespan if with_lifespan else None)
    app.add_middleware(CORSMiddleware, allow_origin_regex=s.cors_origin_regex, allow_credentials=False,
                       allow_methods=["*"], allow_headers=["*"])
    install_error_handlers(app)
    for r in (auth_router, patients_router, devices_router, family_router, media_router, memories_router, scheduling_router,
              activity_router, sos_router, notifications_router, sync_router, conversation_router, system_router):
        app.include_router(r)

    @app.get("/healthz", include_in_schema=False)
    def healthz() -> dict[str, str]:
        return {"status": "ok"}

    @app.get("/readyz", include_in_schema=False)
    def readyz() -> JSONResponse:
        try:
            with session_factory()() as db:
                db.execute(text("SELECT 1"))
            return JSONResponse({"status": "ready"})
        except Exception:  # noqa: BLE001
            return JSONResponse({"status": "not_ready"}, status_code=503)

    @app.get("/v1/ops/scheduler-health")
    def scheduler_health() -> dict[str, object]:
        from sqlalchemy import func, select

        from aunim.core.clock import utcnow
        from aunim.scheduling.models import Job

        with session_factory()() as db:
            last = db.scalar(select(func.max(Job.done_at)))
            pending = db.scalar(select(func.count()).select_from(Job).where(Job.done_at.is_(None))) or 0
            failed = db.scalar(select(func.count()).select_from(Job).where(Job.attempts > 0, Job.done_at.is_(None))) or 0
        stale = last is None or (utcnow() - last).total_seconds() > 300
        return {"last_job_done_at": last.isoformat() if last else None, "pending_jobs": pending, "retrying_jobs": failed,
                "healthy": not stale}

    # Serve the Flutter web build (same origin as the API) when it has been built.
    web = s.web_app_dir
    if web.exists() and (web / "index.html").exists():
        app.mount("/app", _RevalidatedStaticFiles(directory=web, html=True), name="app")

        @app.get("/", include_in_schema=False)
        def root() -> RedirectResponse:
            return RedirectResponse("/app/")

    app.include_router(conversation_memory_router)
    return app


class _RevalidatedStaticFiles(StaticFiles):
    """Web build files keep their names across releases, so browsers must revalidate (ETag) instead of guessing freshness."""

    async def get_response(self, path: str, scope: Any) -> Any:
        resp = await super().get_response(path, scope)
        resp.headers["Cache-Control"] = "no-cache"
        return resp


app = create_app()
