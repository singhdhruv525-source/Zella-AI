# Scratch only: one sheet per industry, desktop 1280 on the left, phone 390 (top and its list) on the right.
import sys
from PIL import Image, ImageDraw, ImageFont
page, out = sys.argv[1], sys.argv[2]
NAMES = {"dental": "Dental clinic", "hvac": "HVAC", "restaurant": "Restaurant", "beauty-salon": "Beauty salon", "legal": "Legal"}
try: font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 34)
except Exception: font = ImageFont.load_default()
for slug, name in NAMES.items():
    d = Image.open(f"{page}/{slug}-{page.split('/')[-1]}-1280.png").convert("RGB")
    ph = [Image.open(f"{page}/{slug}-{page.split('/')[-1]}-390{x}.png").convert("RGB") for x in ["", "-list"]]
    ph = [p.resize((p.width * 2 // 3, p.height * 2 // 3)) for p in ph]
    H = max(d.height, sum(p.height for p in ph) + 20) + 80
    W = d.width + max(p.width for p in ph) + 60
    s = Image.new("RGB", (W, H), (240, 240, 236))
    ImageDraw.Draw(s).text((20, 20), f"{name}: {page.split('/')[-1].capitalize()} (1280 and 390)", fill=(11, 15, 26), font=font)
    s.paste(d, (20, 80)); y = 80
    for p in ph: s.paste(p, (d.width + 40, y)); y += p.height + 20
    s.save(f"{out}/{slug}-{page.split('/')[-1]}-sheet.jpg", quality=86)
    print(f"{out}/{slug}-{page.split('/')[-1]}-sheet.jpg")
