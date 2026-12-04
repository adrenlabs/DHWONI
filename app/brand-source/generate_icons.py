#!/usr/bin/env python3
"""Generate Android launcher, adaptive and splash assets from the official SVG.

Rules enforced here:
  * The source SVG is never modified — it is rasterised as-is.
  * Aspect ratio is preserved by rendering into a square canvas proportional to
    the artwork, never by stretching.
  * Nothing is recoloured, cropped, rotated or given effects.
  * The only treatment is a flat background plate behind the mark, used where an
    icon must be opaque (legacy launcher icon, adaptive background layer).
"""
import cairosvg
from PIL import Image

SRC = "logo.svg"
ART_W, ART_H = 966, 836           # measured artwork bounds inside the 1930 canvas
MARGIN = 16                       # transparent breathing room, SVG units

BG = (18, 20, 23, 255)            # DwhColors.background #121417 (app console)
WHITE = (255, 255, 255, 255)


def render(size, bg=None, fill_ratio=0.66, scale_art=1.0):
    """Render the logo centred at `size`, optionally on a flat background."""
    work = int(size * 2)  # supersample, then downsample for clean edges
    buf = f"/tmp/_logo_{work}.png"
    cairosvg.svg2png(url=SRC, write_to=buf, output_width=work, output_height=work)

    art = Image.open(buf).convert("RGBA")
    box = art.getbbox()
    art = art.crop(box)  # tight art only; proportions retained

    inner = work * fill_ratio * scale_art
    scale = inner / max(art.width, art.height)
    art = art.resize(
        (max(1, round(art.width * scale)), max(1, round(art.height * scale))),
        Image.LANCZOS,
    )

    canvas = Image.new("RGBA", (work, work), bg if bg else (0, 0, 0, 0))
    canvas.alpha_composite(
        art, ((work - art.width) // 2, (work - art.height) // 2)
    )
    return canvas.resize((size, size), Image.LANCZOS)


def save(img, path):
    img.save(path, "PNG", optimize=True)
    print(f"  {path}  {img.size[0]}x{img.size[1]}")


# ---- 1. Legacy launcher icon (opaque square plate) -------------------------
print("legacy mipmap ic_launcher:")
for dpi, px in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)]:
    save(render(px, bg=BG, fill_ratio=0.70),
         f"../android/app/src/main/res/mipmap-{dpi}/ic_launcher.png")

# ---- 2. Adaptive icon foreground (transparent, inside the 66% safe zone) ---
# Android masks adaptive icons to a shape; only the central 66dp of the 108dp
# layer is guaranteed visible. Art is sized to sit well inside that.
print("adaptive foreground:")
for dpi, px in [("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)]:
    save(render(px, bg=None, fill_ratio=0.56),
         f"../android/app/src/main/res/mipmap-{dpi}/ic_launcher_foreground.png")

# ---- 3. Adaptive icon background (flat plate, no artwork) ------------------
print("adaptive background:")
for dpi, px in [("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)]:
    save(Image.new("RGBA", (px, px), BG),
         f"../android/app/src/main/res/mipmap-{dpi}/ic_launcher_background.png")

# ---- 4. Splash mark (transparent, on the launch_background plate) ----------
print("splash:")
for dpi, px in [("mdpi", 128), ("hdpi", 192), ("xhdpi", 256), ("xxhdpi", 384), ("xxxhdpi", 512)]:
    save(render(px, bg=None, fill_ratio=0.80),
         f"../android/app/src/main/res/drawable-{dpi}/splash_logo.png")

# ---- 5. In-app asset for Flutter (splash / brand marks) -------------------
print("flutter asset:")
save(render(512, bg=None, fill_ratio=0.86), "../assets/branding/logo.png")
save(render(1024, bg=None, fill_ratio=0.86), "../assets/branding/logo@2x.png")
print("done")
