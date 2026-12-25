#!/usr/bin/env python3
"""Builds the website https://open-rain.casteleijn.com into build/website.

    python3 website/build.py            # needs pandoc, for the privacy policy and Markdown

The texts are in content/<language>.json (home pages) and pages/<language>/
(articles). The privacy policy comes from docs/privacy-policy/index.md, the
same file the app's own policy page is made from.

AI agents get every page as Markdown too, from the same texts: at index.md, or
at the page itself if they ask for text/markdown (nginx.conf). /llms.txt lists
those pages.
"""
import hashlib
import html
import json
import math
import re
import shutil
import struct
import subprocess
from pathlib import Path

SITE = "https://open-rain.casteleijn.com"
PLAY = "https://play.google.com/store/apps/details?id=com.casteleijn.openrain"
REPO = "https://github.com/tiborrr/open-rain"
WEB = "https://tiborrr.github.io/open-rain/"
RELEASES = REPO + "/releases/latest"
UPDATED = "2026-12-25"  # for the sitemap: when the home pages' texts last changed

ROOT = Path(__file__).resolve().parent
OUT = ROOT.parent / "build" / "website"
LANGS = ["nl", "en", "de", "fr"]
HOME = {"nl": "/", "en": "/en/", "de": "/de/", "fr": "/fr/"}
PRIVACY = {"nl": "/privacy/", "en": "/en/privacy/"}
T = {l: json.loads((ROOT / f"content/{l}.json").read_text()) for l in LANGS}
# French puts a space inside quotes and before : ; ? !, but never a line break.
def french(text):
    return re.sub(r"(?<=«) | (?=[»:;?!])", "\u00a0", text)


T["fr"] = json.loads(french(json.dumps(T["fr"], ensure_ascii=False)))
INTENSITIES = ["#A0E1FA", "#55A8EE", "#1A5BC4", "#A32BB5", "#E0182D", "#5C0011"]

esc = html.escape
PLAY_ICON = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 3.2v17.6c0 .7.8 1.2 1.4.8l14.7-8.8c.6-.4.6-1.2 0-1.6L6.400 2.400C5.800 2 5 2.500 5 3.200Z"/></svg>'
LOGO = '<svg viewBox="0 0 136 200" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="10" stroke-miterlimit="10" d="M68 10C55 30 6 92 6 132A62 62 0 0 0 130 132C130 92 81 30 68 10ZM24 130.5A18.5 18.5 0 0 1 61 130.5V153.500A18.5 18.5 0 0 1 24 153.5ZM77 177V113H97A16 16 0 0 1 97 145H77M97 145L115 172"/></svg>'


def play_link(lang, source):
    # Play Console shows this in Store analysis: which page brings installs.
    return f"{PLAY}&hl={lang}&referrer=utm_source%3Dwebsite%26utm_medium%3D{source}%26utm_campaign%3D{lang}"


def asset(path):
    """The URL of a static file, new whenever its content is, so it can be
    cached for good."""
    digest = hashlib.sha256((ROOT / "static" / path).read_bytes()).hexdigest()[:8]
    return f"/{path}?v={digest}"


def webp_size(path):
    data = (ROOT / "static" / path).read_bytes()
    if data[12:16] == b"VP8 ":
        w, h = struct.unpack("<HH", data[26:30])
        return w & 0x3FFF, h & 0x3FFF
    if data[12:16] == b"VP8L":
        bits = struct.unpack("<I", data[21:25])[0]
        return (bits & 0x3FFF) + 1, (bits >> 14 & 0x3FFF) + 1
    return 1 + int.from_bytes(data[24:27], "little"), 1 + int.from_bytes(data[27:30], "little")


def image(name, alt, sizes, eager=False):
    small, big = f"img/{name}-480.webp", f"img/{name}.webp"
    (w, h), (sw, _) = webp_size(big), webp_size(small)
    load = 'fetchpriority="high"' if eager else 'loading="lazy" decoding="async"'
    return (f'<img src="{asset(big)}" srcset="{asset(small)} {sw}w, {asset(big)} {w}w" '
            f'sizes="{sizes}" width="{w}" height="{h}" alt="{esc(alt)}" {load}>')


def ld(*items):
    graph = {"@context": "https://schema.org", "@graph": list(items)}
    return f'<script type="application/ld+json">{json.dumps(graph, ensure_ascii=False)}</script>'


ORG = {"@type": "Organization", "@id": SITE + "/#org", "name": "T Ken C Holding BV",
       "url": SITE + "/", "logo": SITE + "/icon-512.png", "sameAs": [REPO]}


def app_ld(lang):
    t = T[lang]
    return {
        "@type": "MobileApplication", "@id": SITE + "/#app", "name": "Open Rain",
        "description": t["description"], "url": SITE + HOME[lang],
        "applicationCategory": "WeatherApplication", "operatingSystem": "Android 7.0+",
        "installUrl": PLAY, "downloadUrl": PLAY, "sameAs": [PLAY, REPO],
        "image": SITE + "/icon-512.png",
        "screenshot": [SITE + f"/img/{lang}-{s}.webp" for s in ("main", "map", "forecast")],
        "featureList": [f["title"] for f in t["features"]],
        "inLanguage": LANGS, "isAccessibleForFree": True,
        "license": REPO + "/blob/main/LICENSE",
        "offers": {"@type": "Offer", "price": "0", "priceCurrency": "EUR"},
        "publisher": {"@id": SITE + "/#org"},
    }


def pandoc(text, *options):
    return subprocess.run(["pandoc", *options], input=text, check=True, capture_output=True, text=True).stdout


def markdown(body):
    """[body], simple HTML, as Markdown with full links."""
    body = re.sub(r'<b class="sw"[^>]*></b>', "", body).replace('href="/', f'href="{SITE}/')
    return pandoc(body, "--from=html", "--to=gfm-raw_html", "--wrap=none")


def page(lang, path, title, description, body, alternates, structured, article=False, script=None):
    """[alternates]: language -> path of the same page in that language."""
    t = T[lang]
    links = "".join(f'<link rel="alternate" hreflang="{l}" href="{SITE}{p}">' for l, p in alternates.items())
    if len(alternates) > 1:
        links += f'<link rel="alternate" hreflang="x-default" href="{SITE}{alternates.get("en", path)}">'
    if path.endswith("/"):  # not the 404 page
        links += f'<link rel="alternate" type="text/markdown" href="{SITE}{path}index.md">'
    og_locales = "".join(f'<meta property="og:locale:alternate" content="{T[l]["locale"]}">'
                         for l in alternates if l != lang)
    home = HOME[lang]
    nav = "".join(f'<a href="{"" if path == home else home}{h}">{esc(x)}</a>' for h, x in t["nav"])
    langs = "".join(
        f'<li><a href="{alternates.get(l, HOME[l])}" hreflang="{l}" lang="{l}"'
        f'{" aria-current=true" if l == lang else ""}>{T[l]["name"]}</a></li>' for l in LANGS)
    f = t["footer"]
    privacy = PRIVACY.get(lang, PRIVACY["en"])
    guides = "".join(f'<li><a href="{a["path"]}">{esc(a["nav"])}</a></li>' for a in ARTICLES if a["lang"] == lang)
    guides = f'<div><h2>{f["guides"]}</h2><ul>{guides}</ul></div>' if guides else ""
    return f"""<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(title)}</title>
<meta name="description" content="{esc(description)}">
<link rel="canonical" href="{SITE}{path}">
{links}
<meta name="robots" content="index, follow, max-image-preview:large">
<meta property="og:type" content="{"article" if article else "website"}">
<meta property="og:site_name" content="Open Rain">
<meta property="og:title" content="{esc(title)}">
<meta property="og:description" content="{esc(description)}">
<meta property="og:url" content="{SITE}{path}">
<meta property="og:locale" content="{t["locale"]}">{og_locales}
<meta property="og:image" content="{SITE}{asset(f"img/og-{lang}.png")}">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">
<meta property="og:image:alt" content="{esc(t["h1"])} | Open Rain">
<meta name="twitter:card" content="summary_large_image">
<meta name="theme-color" content="#E6EFFA" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#0E1720" media="(prefers-color-scheme: dark)">
<link rel="icon" href="/favicon.svg" type="image/svg+xml"><link rel="icon" href="/favicon.png" sizes="32x32">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="preload" href="{FONT}" as="font" type="font/woff2" crossorigin>
<style>{CSS}</style>
{structured}{f'<script src="{asset(script)}" defer></script>' if script else ""}
</head>
<body>
<a class="skip" href="#main">{esc(t["skip"])}</a>
<header class="top wrap"><a class="brand" href="{home}">{LOGO}Open Rain</a><nav>{nav}</nav>
<a class="button small" href="{esc(play_link(lang, "header"))}">{PLAY_ICON}Google Play</a></header>
<main id="main">
{body}
</main>
<footer><div class="wrap">
<div class="cols">
<div><h2>{f["app"]}</h2><ul><li><a href="{esc(play_link(lang, "footer"))}">Google Play</a></li><li><a href="{WEB}">Web</a></li><li><a href="{REPO}">GitHub</a></li><li><a href="{privacy}">{esc(f["privacy"])}</a></li></ul></div>
{guides}
<div><h2>{f["language"]}</h2><ul>{langs}</ul></div>
</div>
<p>{f["sources"]}</p>
<p>{esc(f["trademark"])}</p>
<p>© 2026 T Ken C Holding BV, Deventer</p>
</div></footer>
</body>
</html>
"""


# The rain over Utrecht as the app's chart shows it, in the hero.
# mm/h for each minute from 15:10; static/rain.js lets it rain by these numbers.
RATES = [round(4 * math.sin(math.pi * (i - 20) / 60), 2) if 20 <= i <= 80 else 0 for i in range(121)]
UMBRELLA = ('<svg class="umbrella" viewBox="0 0 72 78" aria-hidden="true"><path class="stick" d="M36 4V68a6 6 0 0 0 12 0"/>'
            '<g><path class="cloth" d="M2 38A34 34 0 0 1 70 38Q64.300 31 58.700 38Q53 31 47.300 38Q41.700 31 36 38Q30.300 31 24.700 38Q19 31 13.300 38Q7.700 31 2 38Z"/>'
            '<path class="fold" d="M36 4Q22 16 24.700 38Q30.300 31 36 38Q41.700 31 47.300 38Q50 16 36 4Z"/></g></svg>')


def rain_curve():
    points = [(i * 10, 200 - 215 * math.log10(1 + rain)) for i, rain in enumerate(RATES)]
    return "M0 200" + "".join(f"L{x:g} {y:.1f}" for x, y in points)


def more_link(link):
    return f'<a class="more" href="{link[0]}">{esc(link[1])}</a>' if link else ""


def home_page(lang):
    t = T[lang]
    curve = rain_curve()
    ticks = "".join(f'<span style="left:{p}%">{label}</span>' for p, label in
                    ((0, t["chartNow"]), (16.67, "15:30"), (41.67, "16:00"), (66.67, "16:30"), (91.67, "17:00")))
    features = "".join(
        f'<article class="feature {f["shot"]}"><div><h3>{esc(f["title"])}</h3><p>{esc(f["text"])}</p>{more_link(f.get("link"))}</div>'
        f'<figure>{image(lang + "-" + f["shot"], f["alt"], "(max-width: 760px) 86vw, 480px" if f["shot"] in ("alert", "widget") else "(max-width: 760px) 70vw, 320px")}</figure></article>'
        for f in t["features"])
    scale = "".join(f'<li style="--c:{c}"><b>{n}</b><span>{esc(x)}</span></li>'
                    for c, (n, x) in zip(INTENSITIES, t["scale"]))
    privacy = "".join(f"<div><h3>{esc(a)}</h3><p>{esc(b)}</p></div>" for a, b in t["privacy"])
    target = {"play": play_link(lang, "platforms"), "web": WEB, "releases": RELEASES}
    platforms = "".join(
        f'<li><h3>{esc(a)}</h3><p>{esc(b)}</p><a class="more" href="{esc(target[k])}">{esc(x)}</a></li>'
        for a, b, k, x in t["platforms"])
    faq = "".join(f"<details><summary>{esc(q)}</summary><p>{a}</p></details>" for q, a in t["faq"])
    features_id, _, faq_id = (h[1:] for h, _ in t["nav"])
    cta = (f'<div class="actions"><a class="button" href="{{}}">{PLAY_ICON}{esc(t["play"])}</a>'
           f'<a class="button quiet" href="{WEB}">{esc(t["web"])}</a></div>')
    body = f"""<section class="hero"><div class="wrap">
<div class="say"><h1>{esc(t["h1"])}</h1><p class="lead">{esc(t["lead"])}</p>
{cta.format(esc(play_link(lang, "hero")))}<p class="facts">{esc(t["facts"])}</p></div>
<div class="phone">{image(lang + "-main", t["heroAlt"], "(max-width: 760px) 74vw, 340px", eager=True)}</div>
</div>
<div class="rain" data-start="15:10" data-rates="{",".join(f"{x:g}" for x in RATES)}">
<svg viewBox="0 0 1200 200" preserveAspectRatio="none" role="img" aria-label="{esc(t["chartNote"])}"><path class="area" d="{curve}L1200 200Z"/><path class="line" d="{curve}"/></svg>
<div class="ticks" aria-hidden="true">{ticks}</div>
{UMBRELLA}<div class="grab"><input id="moment" type="range" min="0" max="120" value="32" aria-label="{esc(t["umbrella"]["drag"])}"></div></div>
<div class="now"><div class="wrap"><button class="play" type="button" data-play="{esc(t["umbrella"]["play"])}" data-pause="{esc(t["umbrella"]["pause"])}" aria-label="{esc(t["umbrella"]["pause"])}"><svg viewBox="0 0 24 24" aria-hidden="true"><path class="bars" d="M7 5h3.500v14H7zM13.500 5H17v14h-3.500z"/><path class="go" d="M8 4.500v15l12-7.500z"/></svg></button>
<p><time></time> <span data-before="{esc(t["umbrella"]["before"])}" data-after="{esc(t["umbrella"]["after"])}"></span></p><p class="hint">{esc(t["umbrella"]["drag"])}</p></div></div></section>
<section id="{features_id}" class="wrap features"><h2>{esc(t["featuresTitle"])}</h2>{features}</section>
<section class="intensity"><div class="wrap"><h2>{esc(t["scaleTitle"])}</h2><p>{esc(t["scaleText"])}</p>
<ol class="levels">{scale}</ol><p class="unit">mm/h</p>{more_link(t["scaleLink"])}</div></section>
<section id="privacy" class="private"><div class="wrap"><h2>{esc(t["privacyTitle"])}</h2><div class="three">{privacy}</div>
<p><a class="more" href="{PRIVACY.get(lang, PRIVACY["en"])}">{esc(t["privacyLink"])}</a> <a class="more" href="{REPO}">{esc(t["sourceLink"])}</a></p></div></section>
<section class="wrap platforms"><h2>{esc(t["platformsTitle"])}</h2><ul>{platforms}</ul></section>
<section id="{faq_id}" class="wrap faq"><h2>{esc(t["faqTitle"])}</h2><div>{faq}</div></section>
<section class="end"><div class="wrap"><h2>{esc(t["endTitle"])}</h2>{cta.format(esc(play_link(lang, "end")))}</div></section>"""
    structured = ld(
        ORG,
        {"@type": "WebSite", "@id": SITE + "/#site", "name": "Open Rain", "url": SITE + "/",
         "inLanguage": LANGS, "publisher": {"@id": SITE + "/#org"}},
        app_ld(lang),
        {"@type": "FAQPage", "inLanguage": lang, "mainEntity": [
            {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a.replace('href="/', f'href="{SITE}/')}}
            for q, a in t["faq"]]})
    return page(lang, HOME[lang], t["title"], t["description"], body, HOME, structured, script="rain.js")


def home_markdown(lang):
    t = T[lang]
    target = {"play": PLAY, "web": WEB, "releases": RELEASES}

    def bullets(items):
        return "<ul>" + "".join(f"<li><strong>{esc(a)}</strong>: {b}</li>" for a, b in items) + "</ul>"

    def link(to):
        return f' <a href="{to[0]}">{esc(to[1])}</a>' if to else ""

    return markdown(
        f'<h1>Open Rain: {esc(t["h1"])}</h1><p>{esc(t["lead"])}</p><p>{esc(t["facts"])}</p>'
        f'<h2>{esc(t["featuresTitle"])}</h2>' + bullets((f["title"], esc(f["text"]) + link(f.get("link"))) for f in t["features"])
        + f'<h2>{esc(t["scaleTitle"])}</h2><p>{esc(t["scaleText"])}{link(t["scaleLink"])}</p>'
        + bullets((f"{n} mm/h", esc(x)) for n, x in t["scale"])
        + f'<h2>{esc(t["privacyTitle"])}</h2>' + bullets((a, esc(b)) for a, b in t["privacy"])
        + f'<p>{link((PRIVACY.get(lang, PRIVACY["en"]), t["privacyLink"]))} · {link((REPO, t["sourceLink"]))}</p>'
        + f'<h2>{esc(t["platformsTitle"])}</h2>' + bullets((a, esc(b) + link((target[k], x))) for a, b, k, x in t["platforms"])
        + f'<h2>{esc(t["faqTitle"])}</h2>' + "".join(f"<h3>{esc(q)}</h3><p>{a}</p>" for q, a in t["faq"])
        + f'<hr><p>{t["footer"]["sources"]}</p>')


def llms_txt():
    """The index for AI agents (https://llmstxt.org)."""
    def item(name, path, about):
        return f"- [{name}]({SITE}{path}index.md): {about}\n"

    def articles(lang):
        return "".join(item(a["nav"], a["path"], a["description"]) for a in ARTICLES if a["lang"] == lang)

    en = T["en"]
    others = "".join(f"\n## {T[l]['name']}\n\n" + item("Open Rain", HOME[l], T[l]["description"]) + articles(l)
                     + (item("Privacybeleid", PRIVACY[l], "Welke gegevens de app gebruikt en waar ze naartoe gaan.") if l == "nl" else "")
                     for l in LANGS if l != "en")
    platforms = "".join(f"- {name}: {about}\n" for name, about, *_ in en["platforms"])
    return f"""# Open Rain

> {en["description"]}

{en["lead"]}

{platforms}
## English

{item("Open Rain", HOME["en"], "Features, platforms, privacy and frequently asked questions.")}{articles("en")}{item("Privacy policy", PRIVACY["en"], "What data the app uses and where it goes.")}
## Get the app

- [Google Play]({PLAY}): Android, with rain alerts and the widget
- [Web version]({WEB}): for iPhone, iPad and any browser
- [Downloads]({RELEASES}): macOS and Linux
- [Source code]({REPO}): MIT licence
{others}"""


def read_article(file):
    head, body = file.read_text().removeprefix("<!--\n").split("-->\n", 1)
    meta = dict(line.split(": ", 1) for line in head.strip().splitlines())
    lang = file.parent.name
    if lang == "fr":
        meta, body = {k: french(v) for k, v in meta.items()}, re.sub(r"(>[^<]*)", lambda m: french(m[0]), body)
    meta.setdefault("updated", meta["date"])
    return meta | {"lang": lang, "path": f"{'' if lang == 'nl' else '/' + lang}/{file.stem}/", "body": body}


def article_image(lang, shot):
    t = T[lang]
    alt = t["heroAlt"] if shot == "main" else next(f["alt"] for f in t["features"] if f["shot"] == shot)
    return f'<figure class="{shot}">{image(f"{lang}-{shot}", alt, "(max-width: 760px) 86vw, 440px" if shot == "widget" else "300px")}</figure>'


def article_markdown(a):
    body = re.sub(r"{image:\w+}", "", a["body"]).replace("{web}", WEB).replace("{play}", PLAY)
    # The date below the title: agents judge by it whether a text is still true.
    return markdown(body.replace("</h1>", f"</h1><p>Open Rain, {a['updated']}</p>", 1))


def article_page(a):
    lang = a["lang"]
    t = T[lang]
    body = a["body"].replace("{web}", WEB).replace("{play}", esc(play_link(lang, "article")))
    body = re.sub(r"{image:(\w+)}", lambda m: article_image(lang, m[1]), body)
    heading = html.unescape(re.sub("<[^>]+>", "", re.search("<h1>(.*?)</h1>", body)[1]))
    body = f"""<article class="wrap prose">{body}</article>
<section class="end"><div class="wrap"><h2>{esc(t["endTitle"])}</h2><div class="actions"><a class="button" href="{esc(play_link(lang, "article-end"))}">{PLAY_ICON}{esc(t["play"])}</a><a class="button quiet" href="{WEB}">{esc(t["web"])}</a></div></div></section>"""
    alternates = {x["lang"]: x["path"] for x in ARTICLES if x["pair"] == a["pair"]}
    structured = ld(
        ORG,
        {"@type": "Article", "headline": heading, "description": a["description"], "inLanguage": lang,
         "datePublished": a["date"], "dateModified": a["updated"], "mainEntityOfPage": SITE + a["path"],
         "image": SITE + f"/img/og-{lang}.png", "author": {"@id": SITE + "/#org"}, "publisher": {"@id": SITE + "/#org"}},
        {"@type": "BreadcrumbList", "itemListElement": [
            {"@type": "ListItem", "position": 1, "name": "Open Rain", "item": SITE + HOME[lang]},
            {"@type": "ListItem", "position": 2, "name": a["nav"], "item": SITE + a["path"]}]})
    return page(lang, a["path"], a["title"], a["description"], body,
                dict(sorted(alternates.items(), key=lambda x: LANGS.index(x[0]))), structured, article=True)


def privacy_page(lang):
    """When the policy last changed, the page, and its Markdown."""
    # The policy has a title with its date, then "## Nederlands" and "## English".
    head, *parts = re.split(r"^## (?:Nederlands|English)$", (ROOT.parent / "docs/privacy-policy/index.md").read_text(), flags=re.M)
    updated = re.search(r"\d{4}-\d\d-\d\d", head)[0]
    text = dict(zip(("nl", "en"), parts, strict=True))[lang].strip().removesuffix("---")
    source = pandoc(text, "--from=gfm", "--to=gfm", "--shift-heading-level-by=-1", "--wrap=none")
    text = pandoc(text, "--from=gfm", "--to=html", "--shift-heading-level-by=-1")
    text = text.replace("<table>", '<div class="table"><table>').replace("</table>", "</table></div>")
    title, date, description = {
        "nl": ("Privacybeleid", "Laatst bijgewerkt", "Welke gegevens Open Rain gebruikt, waar ze naartoe gaan en wat je rechten zijn. Geen account, geen advertenties en geen tracking."),
        "en": ("Privacy policy", "Last updated", "What data Open Rain uses, where it goes and what your rights are. No account, no advertising and no tracking."),
    }[lang]
    return updated, page(lang, PRIVACY[lang], f"{title} | Open Rain", description,
                         f'<article class="wrap prose"><h1>{title}</h1><p>{date}: {updated}</p>{text}</article>', PRIVACY, ld(ORG)), \
        f"# {title} | Open Rain\n\n{date}: {updated}\n\n{source}"


def not_found():
    body = f"""<article class="wrap prose"><h1>Hier is het droog</h1>
<p class="lead">Deze pagina bestaat niet. <span lang="en">This page does not exist.</span></p>
<p><a class="button" href="/">Naar Open Rain</a> <a class="button quiet" href="/en/" lang="en">Open Rain in English</a></p></article>"""
    return page("nl", "/404.html", "Pagina niet gevonden | Open Rain", "Deze pagina bestaat niet.", body, {"nl": "/"}, "") \
        .replace("index, follow, max-image-preview:large", "noindex").replace(f'<link rel="canonical" href="{SITE}/404.html">\n', "")


def write(path, text):
    file = OUT / path.lstrip("/")
    if path.endswith("/"):
        file /= "index.html"
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(text)


CSS = re.sub(r"\s*\n\s*", "", re.sub(r"/\*.*?\*/", "", (ROOT / "style.css").read_text(), flags=re.S))
FONT = asset("fonts/bricolage-latin.woff2")
CSS = CSS.replace("/fonts/bricolage-latin.woff2", FONT)
ARTICLES = sorted((read_article(f) for f in ROOT.glob("pages/*/*.html")), key=lambda a: (a["lang"], a["pair"] != "guide"))


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    shutil.copytree(ROOT / "static", OUT, ignore=shutil.ignore_patterns(".DS_Store"))
    web = ROOT.parent / "web"
    for source, name in (("favicon.svg", "favicon.svg"), ("favicon.png", "favicon.png"), ("favicon.png", "favicon.ico"),
                         ("icons/apple-touch-icon.png", "apple-touch-icon.png"), ("icons/Icon-512.png", "icon-512.png")):
        shutil.copy(web / source, OUT / name)
    urls = []  # (path, alternates, when it last changed)
    for lang in LANGS:
        write(HOME[lang], home_page(lang))
        write(HOME[lang] + "index.md", home_markdown(lang))
        urls.append((HOME[lang], HOME, UPDATED))
    for a in ARTICLES:
        write(a["path"], article_page(a))
        write(a["path"] + "index.md", article_markdown(a))
        urls.append((a["path"], {x["lang"]: x["path"] for x in ARTICLES if x["pair"] == a["pair"]}, a["updated"]))
    for lang, path in PRIVACY.items():
        updated, text, source = privacy_page(lang)
        write(path, text)
        write(path + "index.md", source)
        urls.append((path, PRIVACY, updated))
    write("/404.html", not_found())
    write("/llms.txt", llms_txt())
    write("/robots.txt", f"User-agent: *\nAllow: /\n\nSitemap: {SITE}/sitemap.xml\n")
    entries = "".join(
        f"<url><loc>{SITE}{p}</loc><lastmod>{updated}</lastmod>"
        + "".join(f'<xhtml:link rel="alternate" hreflang="{l}" href="{SITE}{q}"/>' for l, q in alt.items())
        + (f'<xhtml:link rel="alternate" hreflang="x-default" href="{SITE}{alt["en"]}"/>' if "en" in alt else "")
        + "</url>\n" for p, alt, updated in urls)
    write("/sitemap.xml", '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
          f'xmlns:xhtml="http://www.w3.org/1999/xhtml">\n{entries}</urlset>\n')
    print(f"{len(urls)} pages in {OUT}")


if __name__ == "__main__":
    main()
