"""Single-use email ownership links and SMTP delivery."""
from datetime import timedelta
from email.message import EmailMessage
import smtplib
import ssl
from urllib.parse import quote

from sqlalchemy import select, update
from sqlalchemy.orm import Session

from aunim.auth.models import RefreshToken, User
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.errors import AppError, Unavailable
from aunim.core.security import hash_password, hash_token, new_opaque_token


def require_mailer() -> None:
    s = get_settings()
    if not s.smtp_host or not s.smtp_from or not s.public_base_url.startswith(("https://", "http://localhost")):
        raise Unavailable("Email verification is temporarily unavailable.", code="email_unavailable")


def deliver(address: str, token: str) -> None:
    require_mailer()
    s = get_settings()
    link = f"{s.public_base_url.rstrip('/')}/v1/auth/verify-email#token={quote(token)}"
    msg = EmailMessage()
    msg["From"] = s.smtp_from
    msg["To"] = address
    msg["Subject"] = "Verify your AUNiM email"
    msg.set_content(f"Verify your email and set your password using this link within {s.email_token_minutes} minutes.\n\n{link}\n\nIf you did not request this, ignore this email.")
    try:
        if s.smtp_ssl:
            connection = smtplib.SMTP_SSL(s.smtp_host, s.smtp_port, timeout=15, context=ssl.create_default_context())
        else:
            connection = smtplib.SMTP(s.smtp_host, s.smtp_port, timeout=15)
        with connection as smtp:
            if not s.smtp_ssl:
                smtp.starttls(context=ssl.create_default_context())
            if s.smtp_username:
                smtp.login(s.smtp_username, s.smtp_password)
            smtp.send_message(msg)
    except (OSError, smtplib.SMTPException) as exc:
        raise Unavailable("Could not send the verification email. Please try again.", code="email_unavailable") from exc


def issue(db: Session, user: User) -> None:
    require_mailer()
    now = utcnow()
    token = new_opaque_token("verify")
    # Atomic cooldown also prevents concurrent resend requests from sending multiple links.
    result = db.execute(update(User).where(
        User.id == user.id, User.email_verified_at.is_(None),
        (User.email_sent_at.is_(None) | (User.email_sent_at <= now - timedelta(seconds=60))),
    ).values(email_token_hash=hash_token(token), email_token_expires_at=now + timedelta(minutes=get_settings().email_token_minutes),
             email_sent_at=now))
    db.commit()
    if result.rowcount:
        try:
            deliver(user.email, token)
        except Unavailable:
            # Permit retry after a delivery failure, while invalidating the failed link.
            db.execute(update(User).where(User.id == user.id, User.email_token_hash == hash_token(token))
                       .values(email_token_hash=None, email_token_expires_at=None, email_sent_at=None))
            db.commit()
            raise


def verify(db: Session, token: str, password: str) -> None:
    now = utcnow()
    user_id = db.scalar(select(User.id).where(User.email_token_hash == hash_token(token)))
    result = db.execute(update(User).where(
        User.email_token_hash == hash_token(token), User.email_token_expires_at > now,
        User.email_verified_at.is_(None), User.disabled_at.is_(None),
    ).values(email_verified_at=now, password_hash=hash_password(password),
             email_token_hash=None, email_token_expires_at=None, email_sent_at=None))
    if not result.rowcount:
        db.rollback()
        raise AppError("This verification link is invalid or expired. Request a new one.", code="invalid_verification")
    db.execute(update(RefreshToken).where(RefreshToken.user_id == user_id, RefreshToken.revoked_at.is_(None))
               .values(revoked_at=now))
    db.commit()
