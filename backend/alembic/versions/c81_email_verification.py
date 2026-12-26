"""Email ownership verification."""
import sqlalchemy as sa
from alembic import op

revision = "c81_email_verification"
down_revision = "b72_conversation_memory"
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table("users") as batch:
        batch.add_column(sa.Column("email_verified_at", sa.DateTime(timezone=True)))
        batch.add_column(sa.Column("email_token_hash", sa.String(64)))
        batch.add_column(sa.Column("email_token_expires_at", sa.DateTime(timezone=True)))
        batch.add_column(sa.Column("email_sent_at", sa.DateTime(timezone=True)))
        batch.create_index("ix_users_email_token_hash", ["email_token_hash"], unique=True)


def downgrade():
    with op.batch_alter_table("users") as batch:
        batch.drop_index("ix_users_email_token_hash")
        for name in ("email_sent_at", "email_token_expires_at", "email_token_hash", "email_verified_at"):
            batch.drop_column(name)
