# Scratch only: one desktop sheet per industry: 1280 and 1440 full pages, then the drawer, More and the dialog at 1280.
from PIL import Image, ImageDraw, ImageFont
import os
NAMES = {"dental": "Dental clinic", "hvac": "HVAC", "restaurant": "Restaurant", "beauty-salon": "Beauty salon", "legal": "Legal"}
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 34)
small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 24)
for slug, name in NAMES.items():
    a = Image.open(f"desk/{slug}-1280.png").convert("RGB"); b = Image.open(f"desk/{slug}-1440.png").convert("RGB")
    extras = [(f"desk/{slug}-1280-{k}.png", t) for k, t in [("drawer", "Row opened: the drawer"), ("more", "More (secondary actions)"), ("dialog", "Primary action: the dialog")]]
    extras = [(Image.open(p).convert("RGB"), t) for p, t in extras if os.path.exists(p)]
    extras = [(e.resize((e.width * 3 // 5, e.height * 3 // 5)), t) for e, t in extras]
    colw = max([e.width for e, _ in extras] + [0])
    H = max(a.height, b.height, sum(e.height + 50 for e, _ in extras)) + 90
    W = a.width + b.width + colw + 80
    s = Image.new("RGB", (W, H), (240, 240, 236)); d = ImageDraw.Draw(s)
    d.text((20, 20), f"{name}: Today on desktop (1280, 1440, and the pop-ups)", fill=(11, 15, 26), font=font)
    s.paste(a, (20, 80)); s.paste(b, (a.width + 40, 80)); y = 80
    for e, t in extras:
        d.text((a.width + b.width + 60, y), t, fill=(60, 60, 60), font=small); s.paste(e, (a.width + b.width + 60, y + 34)); y += e.height + 50
    s.save(f"{slug}-today-desktop-sheet.jpg", quality=84); print(os.path.abspath(f"{slug}-today-desktop-sheet.jpg"))
