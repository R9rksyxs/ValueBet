from PIL import Image, ImageDraw
import os
os.makedirs("Resources/AppIcon.iconset", exist_ok=True)
img = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle([100, 100, 924, 924], 185, fill=(14, 59, 46, 255))
for i, h in enumerate([180, 290, 430]):
    x = 250 + i * 200
    d.rounded_rectangle([x, 750 - h, x + 124, 750], 28, fill=(120, 224, 143, 255))
d.line([(250, 420), (470, 330), (580, 370), (770, 220)], fill=(255, 255, 255, 255), width=36, joint="curve")
d.ellipse([735, 185, 805, 255], fill=(255, 255, 255, 255))
for s in (16, 32, 128, 256, 512):
    img.resize((s, s), Image.LANCZOS).save(f"Resources/AppIcon.iconset/icon_{s}x{s}.png")
    img.resize((s * 2, s * 2), Image.LANCZOS).save(f"Resources/AppIcon.iconset/icon_{s}x{s}@2x.png")
