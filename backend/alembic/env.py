"""Alembic environment. Imports every model module so autogenerate sees the full schema."""

from __future__ import annotations
from aunim.conversation import memory  # noqa: F401

from logging.config import fileConfig

from sqlalchemy import engine_from_config, pool

import aunim.activity.models  # noqa: F401
import aunim.audit.models  # noqa: F401
import aunim.auth.models  # noqa: F401
import aunim.devices.models  # noqa: F401
import aunim.family.models  # noqa: F401
import aunim.media.models  # noqa: F401
import aunim.memories.models  # noqa: F401
import aunim.notifications.models  # noqa: F401
import aunim.patients.models  # noqa: F401
import aunim.scheduling.models  # noqa: F401
import aunim.sos.models  # noqa: F401
import aunim.system.models  # noqa: F401
from alembic import context
from aunim.core.config import get_settings
from aunim.core.db import Base

config = context.config
if config.config_file_name is not None and not config.attributes.get("skip_logging"):
    fileConfig(config.config_file_name, disable_existing_loggers=False)
if not config.get_main_option("sqlalchemy.url") or "driver://" in config.get_main_option("sqlalchemy.url", ""):
    config.set_main_option("sqlalchemy.url", get_settings().database_url)
target_metadata = Base.metadata


def run_migrations_offline() -> None:
    context.configure(url=config.get_main_option("sqlalchemy.url"), target_metadata=target_metadata, literal_binds=True,
                      render_as_batch=True)
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    connectable = engine_from_config(config.get_section(config.config_ini_section, {}), prefix="sqlalchemy.",
                                     poolclass=pool.NullPool)
    with connectable.connect() as connection:
        context.configure(connection=connection, target_metadata=target_metadata,
                          render_as_batch=connection.dialect.name == "sqlite")
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
