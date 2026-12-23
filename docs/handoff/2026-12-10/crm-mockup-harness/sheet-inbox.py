# Scratch only: one Inbox sheet per industry: desktop 1280 and 1440 (a conversation open), the New callback dialog, and
# the phone list and an opened conversation at 390.
from PIL import Image, ImageDraw, ImageFont
import os
NAMES = {"dental": "Dental clinic", "hvac": "HVAC", "restaurant": "Restaurant", "beauty-salon": "Beauty salon", "legal": "Legal"}
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 34)
small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 24)
for slug, name in NAMES.items():
    a = Image.open(f"inbox/{slug}-1280.png").convert("RGB"); b = Image.open(f"inbox/{slug}-1440.png").convert("RGB")
    dlg = Image.open(f"inbox/{slug}-1280-menu.png").convert("RGB"); dlg = dlg.resize((dlg.width * 3 // 5, dlg.height * 3 // 5))
    ph = [Image.open(f"inbox/{slug}-390{x}.png").convert("RGB") for x in ["", "-open", "-menu"]]
    ph = [p.resize((p.width // 2, p.height // 2)) for p in ph]
    W = a.width + b.width + max(dlg.width, sum(p.width for p in ph) + 20) + 80
    H = max(a.height, b.height, dlg.height + ph[0].height + 120) + 90
    s = Image.new("RGB", (W, H), (240, 240, 236)); d = ImageDraw.Draw(s)
    d.text((20, 20), f"{name}: Inbox, texts and email (1280, 1440 with a conversation open; picker menu; phone 390)", fill=(11, 15, 26), font=font)
    s.paste(a, (20, 80)); s.paste(b, (a.width + 40, 80)); x = a.width + b.width + 60
    d.text((x, 80), "Assigned to: the picker menu open", fill=(60, 60, 60), font=small); s.paste(dlg, (x, 114))
    y = 114 + dlg.height + 30
    d.text((x, y), "Phone: the list, a conversation, the Priority sheet", fill=(60, 60, 60), font=small)
    for p in ph: s.paste(p, (x, y + 34)); x += p.width + 20
    s.save(f"{slug}-inbox-sheet.jpg", quality=84); print(os.path.abspath(f"{slug}-inbox-sheet.jpg"))
