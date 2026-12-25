"""Media pipeline (T3.2): typed size limits, EXIF stripping, resize + thumbnail, audio loudness normalisation,
video poster frames. Files live under patient-scoped keys and are served only through short-lived signed URLs."""

from __future__ import annotations

import io
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageOps
from sqlalchemy.orm import Session

from aunim.core.config import get_settings
from aunim.core.errors import AppError, NotFound
from aunim.core.security import sign_path
from aunim.media.models import Media

ALLOWED_MIME: dict[str, set[str]] = {
    "photo": {"image/jpeg", "image/png", "image/webp"},
    "audio": {"audio/mpeg", "audio/mp4", "audio/aac", "audio/x-m4a", "audio/m4a", "audio/wav", "audio/x-wav",
              "audio/webm", "audio/ogg", "audio/opus"},
    "video": {"video/mp4", "video/quicktime", "video/webm"},
}
PHOTO_MAX_EDGE = 2048
THUMB_EDGE = 480


def limit_for(kind: str) -> int:
    s = get_settings()
    return {"photo": s.max_photo_bytes, "audio": s.max_audio_bytes, "video": s.max_video_bytes}[kind]


def validate_declared(kind: str, mime: str, size: int) -> None:
    if kind not in ALLOWED_MIME:
        raise AppError("Unsupported media kind", code="unsupported_kind")
    if mime.lower() not in ALLOWED_MIME[kind]:
        raise AppError(f"Unsupported file type {mime}", code="unsupported_type")
    if size <= 0 or size > limit_for(kind):
        raise AppError(f"File too large (max {limit_for(kind) // (1024 * 1024)} MB)", code="too_large")


def _root() -> Path:
    return get_settings().media_dir


def _key(media: Media, name: str) -> str:
    return f"patients/{media.patient_id}/{media.id}/{name}"


def path_for(key: str) -> Path:
    p = (_root() / key).resolve()
    if not str(p).startswith(str(_root().resolve())):
        raise NotFound("media")
    return p


def _ffprobe_duration_ms(path: Path) -> int | None:
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "json", str(path)],
            capture_output=True, text=True, timeout=60, check=True,
        ).stdout
        return int(float(json.loads(out)["format"]["duration"]) * 1000)
    except (subprocess.SubprocessError, KeyError, ValueError, FileNotFoundError):
        return None


def _process_photo(media: Media, data: bytes) -> None:
    try:
        opened: Image.Image = Image.open(io.BytesIO(data))
        transposed = ImageOps.exif_transpose(opened)  # None only when in_place=True, which this call never sets
        assert transposed is not None
    except Exception as exc:  # noqa: BLE001 - any decoder failure means a bad upload
        raise AppError("Could not read image", code="bad_image") from exc
    img = transposed.convert("RGB")  # drops alpha and every EXIF/GPS block (location stripped by default)
    img.thumbnail((PHOTO_MAX_EDGE, PHOTO_MAX_EDGE))
    media.width, media.height = img.size
    main_key, thumb_key = _key(media, "photo.jpg"), _key(media, "thumb.jpg")
    path_for(main_key).parent.mkdir(parents=True, exist_ok=True)
    img.save(path_for(main_key), "JPEG", quality=88)
    thumb = img.copy()
    thumb.thumbnail((THUMB_EDGE, THUMB_EDGE))
    thumb.save(path_for(thumb_key), "JPEG", quality=82)
    media.storage_key, media.thumb_key, media.mime = main_key, thumb_key, "image/jpeg"


def _process_audio(media: Media, data: bytes) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / "in"
        src.write_bytes(data)
        key = _key(media, "audio.m4a")
        dest = path_for(key)
        dest.parent.mkdir(parents=True, exist_ok=True)
        result = subprocess.run(
            ["ffmpeg", "-y", "-v", "error", "-i", str(src), "-vn", "-ac", "1", "-ar", "44100",
             "-af", "loudnorm=I=-16:TP=-1.5:LRA=11", "-c:a", "aac", "-b:a", "96k", "-map_metadata", "-1", str(dest)],
            capture_output=True, timeout=300,
        )
        if result.returncode != 0:
            raise AppError("Could not process audio", code="bad_audio")
    media.storage_key, media.mime = key, "audio/mp4"
    media.duration_ms = _ffprobe_duration_ms(dest)


def _process_video(media: Media, data: bytes, mime: str) -> None:
    ext = {"video/mp4": "mp4", "video/quicktime": "mov", "video/webm": "webm"}[mime]
    key = _key(media, f"video.{ext}")
    dest = path_for(key)
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / f"in.{ext}"
        src.write_bytes(data)
        # Re-mux without metadata (drops embedded GPS location).
        remux = subprocess.run(
            ["ffmpeg", "-y", "-v", "error", "-i", str(src), "-map_metadata", "-1", "-c", "copy", str(dest)],
            capture_output=True, timeout=600,
        )
        if remux.returncode != 0:
            raise AppError("Could not process video", code="bad_video")
    poster_key = _key(media, "poster.jpg")
    subprocess.run(
        ["ffmpeg", "-y", "-v", "error", "-ss", "1", "-i", str(dest), "-frames:v", "1", "-vf", "scale=960:-2",
         str(path_for(poster_key))],
        capture_output=True, timeout=120,
    )
    media.storage_key, media.mime = key, mime
    media.poster_key = poster_key if path_for(poster_key).exists() else None
    media.duration_ms = _ffprobe_duration_ms(dest)


def store_upload(db: Session, media: Media, data: bytes) -> Media:
    if media.status == "ready":
        raise AppError("Upload already completed", code="already_uploaded")
    validate_declared(media.kind, media.mime, len(data))
    try:
        if media.kind == "photo":
            _process_photo(media, data)
        elif media.kind == "audio":
            _process_audio(media, data)
        else:
            _process_video(media, data, media.mime)
    except AppError as exc:
        media.status, media.error = "failed", exc.code
        db.commit()
        raise
    media.bytes = len(data)
    media.status = "ready"
    db.commit()
    return media


def delete_files(media: Media) -> None:
    folder = path_for(f"patients/{media.patient_id}/{media.id}")
    shutil.rmtree(folder, ignore_errors=True)


def signed_url(media_id: str | None, rendition: str = "original") -> str | None:
    if not media_id:
        return None
    path = f"/v1/media/{media_id}/{rendition}"
    return get_settings().public_base_url.rstrip("/") + sign_path(path)


def relative_signed_url(media_id: str | None, rendition: str = "original") -> str | None:
    """Path-only signed URL; clients prefix their configured server address."""
    if not media_id:
        return None
    return sign_path(f"/v1/media/{media_id}/{rendition}")


def describe(media: Media | None) -> dict[str, object] | None:
    if media is None or media.status != "ready":
        return None
    return {
        "id": media.id,
        "kind": media.kind,
        "mime": media.mime,
        "duration_ms": media.duration_ms,
        "width": media.width,
        "height": media.height,
        "url": relative_signed_url(media.id, "original"),
        "thumb_url": relative_signed_url(media.id, "thumb") if media.thumb_key else None,
        "poster_url": relative_signed_url(media.id, "poster") if media.poster_key else None,
        "recorded_by_family_member_id": media.recorded_by_family_member_id,
        "created_at": media.created_at.isoformat(),
    }


def describe_id(db: Session, media_id: str | None) -> dict[str, object] | None:
    return describe(db.get(Media, media_id)) if media_id else None
