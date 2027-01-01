#!/usr/bin/env python3
"""Makes the pictures of the website and of the Google Play listing.

    tool/store_screenshots.sh            # first: takes the screenshots
    python3 website/graphics.py          # needs Pillow and Google Chrome

Reads build/store/shots/<language>-<screen>.png. Writes website/static/img
(committed, the website needs them) and the pictures in fastlane/metadata/android
(committed too; listings.yml uploads them to Google Play).
"""
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw

import build

ROOT = Path(__file__).resolve().parent
STORE = ROOT.parent / "build" / "store"
SHOTS = STORE / "shots"
PLAY = ROOT.parent / "fastlane" / "metadata" / "android"
PLAY_LANGS = {"nl": "nl-NL", "en": "en-GB", "de": "de-DE", "fr": "fr-FR"}
IMG = ROOT / "static" / "img"
CHROME = (shutil.which("google-chrome") or shutil.which("chromium")
          or "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")

# Where the widget and the notification are on the 1080 x 2424 screenshots, and
# how round their corners are. The widget has no background, so its picture is a
# piece of the wallpaper.
CARDS = {"widget": ((40, 150, 1040, 925), 64), "alert": ((42, 646, 1038, 913), 73)}

STORE_SHOTS = ["main", "map", "alert", "widget", "forecast", "dark"]
DARK = {"nl": "Ook in het donker goed te lezen", "en": "Easy to read in the dark too",
        "de": "Auch im Dunkeln gut lesbar", "fr": "Lisible aussi dans le noir"}


def card(lang, name):
    box, radius = CARDS[name]
    im = Image.open(SHOTS / f"{lang}-{name}.png").convert("RGBA").crop(box)
    mask = Image.new("L", (im.width * 4, im.height * 4))
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, mask.width - 1, mask.height - 1), radius * 4, fill=255)
    im.putalpha(mask.resize(im.size, Image.LANCZOS))
    return im


def web_images(lang):
    for name in ("main", "map", "forecast", "alert", "widget"):
        im = card(lang, name) if name in CARDS else Image.open(SHOTS / f"{lang}-{name}.png").convert("RGB")
        for suffix, width in (("", 980 if name in CARDS else 760), ("-480", 480)):
            size = (width, round(im.height * width / im.width))
            im.resize(size, Image.LANCZOS).save(IMG / f"{lang}-{name}{suffix}.webp", quality=82, method=6)


STYLE = f"""@font-face {{ font-family: B; src: url({(ROOT / 'static/fonts/bricolage-latin.woff2').as_uri()}); font-weight: 400 800 }}
* {{ box-sizing: border-box; margin: 0 }}
body {{ background: #DCE9F8; color: #123153; font-family: B; overflow: hidden; position: relative }}
body.dark {{ background: #123153; color: #F2F7FD }}
h1 {{ letter-spacing: -.025em; line-height: 1.06; font-weight: 700; text-wrap: balance }}
.phone {{ position: absolute; border: 14px solid #0C2238; border-bottom: 0; border-radius: 74px 74px 0 0; box-shadow: 0 30px 90px -20px #12315388 }}
.dark .phone {{ border-color: #35557A }}
svg.rain {{ position: absolute; left: 0; bottom: 0; width: 100% }}
.brand {{ display: flex; align-items: center; font-weight: 700 }}
"""


def rain(height):
    curve = build.rain_curve()
    return (f'<svg class="rain" style="height:{height}px" viewBox="0 0 1200 200" preserveAspectRatio="none">'
            f'<path d="{curve}L1200 200Z" fill="#1F5FBF" opacity=".26"/>'
            f'<path d="{curve}" fill="none" stroke="#1F5FBF" stroke-width="5" vector-effect="non-scaling-stroke"/></svg>')


def shoot(html, size, target):
    """Renders [html] with Chrome to an opaque PNG."""
    with tempfile.TemporaryDirectory() as tmp:
        page = Path(tmp) / "page.html"
        page.write_text(f'<!doctype html><meta charset="utf-8"><style>{STYLE}body{{width:{size[0]}px;height:{size[1]}px}}</style>{html}')
        out = Path(tmp) / "out.png"
        # Chrome's window is taller than its page, so ask for more and cut it.
        subprocess.run([CHROME, "--headless=new", "--hide-scrollbars", "--allow-file-access-from-files", f"--user-data-dir={tmp}/profile",
                        "--force-device-scale-factor=1", "--virtual-time-budget=3000", f"--window-size={size[0]},{size[1] + 200}",
                        f"--screenshot={out}", page.as_uri()], check=True, capture_output=True, timeout=60)
        target.parent.mkdir(parents=True, exist_ok=True)
        Image.open(out).convert("RGB").crop((0, 0, *size)).save(target, optimize=True)


def store_shot(lang, index, name):
    t = build.T[lang]
    title = {"main": t["h1"], "dark": DARK[lang]} | {f["shot"]: f["title"] for f in t["features"]}
    under = "map" if name == "alert" else "main"
    if name in CARDS:
        file = STORE / "cards" / f"{lang}-{name}.png"
        file.parent.mkdir(parents=True, exist_ok=True)
        card(lang, name).save(file)
        inside = (f'<img class="phone" style="width:820px;left:130px;top:{1270 if name == "widget" else 790}px" src="{(SHOTS / f"{lang}-{under}.png").as_uri()}">'
                  f'<img style="position:absolute;left:40px;top:400px;width:1000px;filter:drop-shadow(0 24px 40px #12315355)" src="{file.as_uri()}">')
    else:
        inside = f'<img class="phone" style="width:860px;left:110px;top:400px" src="{(SHOTS / f"{lang}-{name}.png").as_uri()}">'
    body = (f'<body class="{"dark" if name == "dark" else ""}">'
            f'<div style="height:400px;display:grid;place-items:center;padding:0 70px;text-align:center"><h1 style="font-size:92px">{build.esc(title[name])}</h1></div>{inside}</body>')
    shoot(body, (1080, 1920), PLAY / PLAY_LANGS[lang] / "images" / "phoneScreenshots" / f"{index}-{name}.png")


def banner(lang, size, target, k):
    """The preview picture of the website (1200 x 630) and Play's feature graphic."""
    t = build.T[lang]
    w, h = size
    body = (f'<body>{rain(round(h * .4))}'
            f'<div style="position:absolute;left:{64 * k}px;top:0;height:{h * .8}px;width:{w * .56}px;display:grid;align-content:center;gap:{26 * k}px">'
            f'<div class="brand" style="gap:{14 * k}px;font-size:{40 * k}px"><span style="height:{60 * k}px">{build.LOGO.replace("<svg ", "<svg height=100% ")}</span>Open Rain</div>'
            f'<h1 style="font-size:{80 * k}px">{build.esc(t["h1"])}</h1></div>'
            f'<img class="phone" style="width:{400 * k}px;right:{70 * k}px;top:{56 * k}px;border-width:{9 * k}px;border-bottom:0;border-radius:{40 * k}px {40 * k}px 0 0" src="{(SHOTS / f"{lang}-main.png").as_uri()}"></body>')
    shoot(body, size, target)


def main():
    IMG.mkdir(parents=True, exist_ok=True)
    jobs = []
    with ThreadPoolExecutor(4) as pool:
        for lang in build.LANGS:
            jobs.append(pool.submit(web_images, lang))
            jobs.append(pool.submit(banner, lang, (1200, 630), IMG / f"og-{lang}.png", 1))
            jobs.append(pool.submit(banner, lang, (1024, 500), PLAY / PLAY_LANGS[lang] / "images" / "featureGraphic.png", .82))
            jobs += [pool.submit(store_shot, lang, i, name) for i, name in enumerate(STORE_SHOTS, 1)]
        for job in jobs:
            job.result()


if __name__ == "__main__":
    main()
