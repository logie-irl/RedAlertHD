"""Draws the app icon (original artwork): a ship breaking out of a red alert ring on a star-field."""
import math, random
from PIL import Image, ImageDraw, ImageFilter

S = 1024
random.seed(7)
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# Rounded-square plate with a deep blue glow toward the centre.
plate = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(plate)
for i in range(60):
    t = i / 59
    r = int(520 * (1 - t) + 60)
    col = (int(6 + 22 * t), int(9 + 26 * t), int(22 + 50 * t), 255)
    d.ellipse([S / 2 - r, S / 2 - r * 0.95 + 40, S / 2 + r, S / 2 + r * 0.95 + 40], fill=col)
base = Image.new("RGBA", (S, S), (6, 9, 22, 255))
base.alpha_composite(plate.filter(ImageFilter.GaussianBlur(60)))
d = ImageDraw.Draw(base)
for _ in range(170):
    x, y = random.uniform(70, S - 70), random.uniform(70, S - 70)
    r = random.choice([1.5, 1.5, 2, 2.5, 3.5])
    a = random.randint(90, 230)
    d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, a))

def hexagon(cx, cy, r):
    return [(cx + r * math.cos(math.radians(30 + 60 * k)), cy + r * math.sin(math.radians(30 + 60 * k))) for k in range(6)]

# The alert: a glowing red hexagon ring.
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
g = ImageDraw.Draw(glow)
g.polygon(hexagon(S / 2, S / 2 + 10, 372), outline=(255, 45, 35, 255), width=46)
base.alpha_composite(glow.filter(ImageFilter.GaussianBlur(34)))
d = ImageDraw.Draw(base)
d.polygon(hexagon(S / 2, S / 2 + 10, 372), outline=(240, 52, 44, 255), width=26)
d.polygon(hexagon(S / 2, S / 2 + 10, 330), outline=(255, 120, 100, 150), width=5)

# The ship: a broad wedge, nose up, with an engine flare.
flare = Image.new("RGBA", (S, S), (0, 0, 0, 0))
f = ImageDraw.Draw(flare)
f.polygon([(S / 2 - 46, 700), (S / 2 + 46, 700), (S / 2, 900)], fill=(255, 150, 60, 255))
base.alpha_composite(flare.filter(ImageFilter.GaussianBlur(22)))
d = ImageDraw.Draw(base)
hull = [(0, -300), (70, -150), (92, 40), (190, 130), (190, 210), (70, 165), (0, 215), (-70, 165), (-190, 210), (-190, 130), (-92, 40), (-70, -150)]
pts = [(S / 2 + x, S / 2 + 20 + y) for x, y in hull]
d.polygon(pts, fill=(226, 230, 238, 255), outline=(255, 255, 255, 255))
spine = [(0, -300), (26, -150), (30, 40), (0, 215), (-30, 40), (-26, -150)]
d.polygon([(S / 2 + x, S / 2 + 20 + y) for x, y in spine], fill=(150, 160, 178, 255))
d.polygon([(S / 2 - 22, S / 2 - 120), (S / 2 + 22, S / 2 - 120), (S / 2 + 14, S / 2 - 40), (S / 2 - 14, S / 2 - 40)], fill=(240, 52, 44, 255))

# Clip to the rounded square macOS expects.
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([44, 44, S - 44, S - 44], radius=200, fill=255)
img.paste(base, (0, 0), mask)
img.save("Tools/app/AppIcon-1024.png")
