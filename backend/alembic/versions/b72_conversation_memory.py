"""Opt-in conversation summaries."""

import sqlalchemy as sa

from alembic import op

revision = "b72_conversation_memory"
down_revision = "a83a9edde36b"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "conversation_memory_controls",
        sa.Column("patient_id", sa.String(36), primary_key=True),
        sa.Column("enabled", sa.Boolean(), nullable=False),
        sa.Column("generation", sa.Integer(), nullable=False),
    )
    op.create_table(
        "conversation_summaries",
        sa.Column("session_id", sa.String(36), primary_key=True),
        sa.Column("patient_id", sa.String(36), nullable=False),
        sa.Column("revision", sa.Integer(), nullable=False),
        sa.Column("text", sa.Text(), nullable=False),
        sa.Column("memory_id", sa.String(36)),
        sa.Column("updated_at", sa.DateTime(timezone=True)),
        sa.Column("expires_at", sa.DateTime(timezone=True)),
    )
    op.create_index("ix_conversation_summaries_patient_id", "conversation_summaries", ["patient_id"])
    op.create_index("ix_conversation_summaries_expires_at", "conversation_summaries", ["expires_at"])


def downgrade():
    op.drop_table("conversation_summaries")
    op.drop_table("conversation_memory_controls")
