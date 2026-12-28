"""Build the mobile portrait and registered overlay atlas from the editable masters."""
from pathlib import Path
import json
import cv2
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent
OUT = ROOT.parents[1] / "apps/aunim_app/assets/companion"
OUT.mkdir(parents=True, exist_ok=True)
source = ROOT / "source"
base = Image.open(source / "portrait.png").convert("RGBA")
closed = Image.open(source / "blink.png").convert("RGB")
sheet = Image.open(source / "articulation.png").convert("RGB")
consonants = Image.open(source / "consonants.png").convert("RGB")
assert base.size == closed.size == sheet.size == (1254, 1254)
base.resize((627, 627), Image.Resampling.LANCZOS).save(OUT / "portrait.webp", quality=94)
atlas = Image.new("RGBA", (444, 512))
regions = {}
names = "REST AH EE OH OO MBP FV LTD SZ".split()


def register(name, pixels, dest, slot):
    patch = pixels.resize((pixels.width // 2, pixels.height // 2), Image.Resampling.LANCZOS)
    atlas.paste(patch, slot)
    regions[name] = dict(src=[*slot, *patch.size], origin=[v / 2 for v in dest])


def oval(width, height, inner=.78):
    y, x = np.mgrid[-1:1:complex(height), -1:1:complex(width)]
    return np.clip((1 - np.sqrt(x*x + y*y)) / (1-inner), 0, 1)


def mask_image(rgb, alpha):
    out = rgb.convert("RGBA")
    out.putalpha(Image.fromarray(np.uint8(alpha * 255)))
    return out


# One common crop and pivot for every viseme. Feather only outside the lips.
box = (490, 569, 786, 761)
neutral = base.crop(box).convert("RGB")
mask = oval(296, 192, .78)
for i, name in enumerate(names):
    x, y = (i % 3) * 418, (i // 3) * 418
    cell = sheet.crop((x, y, x + 418, y + 418))
    if name in ("FV", "LTD"):
        side = consonants.width // 2
        left = 0 if name == "FV" else side
        cell = consonants.crop((left, 0, left + side, consonants.height)).resize((418, 418), Image.Resampling.LANCZOS)
    # Register the original plate's lip seam at (638, 632).
    patch = cell.crop((7, 110, 411, 372)).resize(neutral.size, Image.Resampling.LANCZOS)
    patch = patch.rotate(2, Image.Resampling.BICUBIC)
    rgb = np.asarray(patch).astype(float)
    ring = (mask > .1) & (mask < .55)
    tint = np.median((np.asarray(neutral) - rgb)[ring], axis=0)
    matched = Image.fromarray(np.uint8(np.clip(rgb + tint, 0, 255)))
    register(name, mask_image(neutral if i == 0 else matched, mask), box[:2], ((i % 3)*148, (i//3)*96))

# Local deformations return smoothly to zero at the crop edges.
def warp(name, box, slot, centers):
    patch = np.asarray(base.crop(box).convert("RGB"))
    h, w = patch.shape[:2]
    y, x = np.indices((h, w), dtype=np.float32)
    shift = np.zeros_like(x)
    for cx, cy, rx, ry, amount in centers:
        shift += amount * np.exp(-((x-cx)/rx)**2 - ((y-cy)/ry)**2)
    warped = cv2.remap(patch, x, y-shift, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    register(name, mask_image(Image.fromarray(warped), oval(w, h, .86)), box[:2], slot)


# Use independent masks for the two closed eyelids.
eyes = (410, 378, 854, 492)
eye_mask = np.zeros((114, 444))
for left in (0, 222):
    eye_mask[:, left:left+222] = oval(222, 114, .76)
register("blink", mask_image(closed.crop(eyes), eye_mask), eyes[:2], (0, 288))
warp("browRaise", (401, 306, 861, 412), (0, 348),
     [(115, 55, 85, 33, -7), (342, 49, 83, 33, -7)])
warp("cheekLift", (401, 477, 873, 651), (0, 405),
     [(91, 95, 72, 62, -7), (381, 88, 70, 62, -7)])
warp("jawOpen", (483, 667, 793, 819), (240, 348),
     [(155, 100, 118, 57, 12)])
atlas.save(OUT / "rig.webp", lossless=True)
(OUT / "rig.json").write_text(json.dumps(regions, indent=2) + "\n")
