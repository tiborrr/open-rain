#!/usr/bin/env python3
"""Publishes to Google Play, updates store listings and their pictures, and rolls a release out.

    tool/play.py publish <aab> <version> <internal|production>
    tool/play.py rollout <show|advance|halt|resume|complete>
    tool/play.py listings [metadata-dir]

release.yml, rollout.yml and listings.yml run it; PLAY_TOKEN is a Google access
token. With DRY_RUN=true Google checks the change, but it is thrown away.

Everything happens in one Play "edit": all of it goes live, or nothing.
"""

import hashlib
import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

PACKAGE = "com.casteleijn.openrain"
API = "https://androidpublisher.googleapis.com"
APP = f"/androidpublisher/v3/applications/{PACKAGE}"

# Play Store character limits per locale.
LISTING_LIMITS = {
    "title": ("title.txt", 30),
    "shortDescription": ("short_description.txt", 80),
    "fullDescription": ("full_description.txt", 4000),
}

# Where fastlane keeps the pictures of a listing, and how many Play accepts.
# Play shows them in the order of their file names.
LISTING_IMAGES = {
    "phoneScreenshots": ("images/phoneScreenshots/*.png", 2, 8),
    "featureGraphic": ("images/featureGraphic.png", 1, 1),
}

# How old a release must be for each share of the users. A new one starts with
# the first; the daily run of rollout.yml does the rest.
GRADUAL = [(timedelta(0), 0.2), (timedelta(days=1), 0.5), (timedelta(days=3), 1.0)]
AT_ONCE = [(timedelta(0), 1.0)]

# With few users, a small share of them finds no problems and only keeps the
# rest on an old version. Change it to GRADUAL when there are enough.
STEPS = AT_ONCE


def share_at(age):
    return [share for after, share in STEPS if age >= after][-1]


def with_share(release, share):
    """[release] for [share] of the users; Play has no share for everybody."""
    release = {k: v for k, v in release.items() if k != "userFraction"}
    if share >= 1:
        return {**release, "status": "completed"}
    return {**release, "status": "inProgress", "userFraction": share}


def staged(current, new):
    """Production's releases when [new] starts: the version that everybody has
    stays for the others, if any. One that was still rolling out is replaced."""
    new = with_share(new, STEPS[0][1])
    if new["status"] == "completed":
        return [new]
    return [new, *[r for r in current if r["status"] == "completed"][:1]]


def is_rolling(release):
    # Without a share it was halted in Play Console, after everybody had it.
    return release["status"] in ("inProgress", "halted") and "userFraction" in release


def changed(current, action, age_of):
    """Production's releases after [action], or None when nothing changes."""
    rolling = [r for r in current if is_rolling(r)]
    if not rolling:
        return None
    release = rolling[0]
    share = release["userFraction"]
    is_halted = release["status"] == "halted"
    if action == "advance":
        # Someone halted it for a reason, and a share never goes down.
        age = None if is_halted else age_of(release["name"])
        if age is None or share_at(age) <= share:
            return None
        release = with_share(release, share_at(age))
    elif action == "halt" and not is_halted:
        release = {**release, "status": "halted"}
    elif action == "resume" and is_halted:
        release = with_share(release, share)
    elif action == "complete":
        release = with_share(release, 1)
    else:
        return None
    if release["status"] == "completed":
        return [release]
    return [release, *(r for r in current if r["status"] == "completed")]


def age_on_github(version):
    """How long ago release.yml finished [version], or None if it did not."""
    request = urllib.request.Request(
        f"https://api.github.com/repos/{os.environ['GITHUB_REPOSITORY']}"
        f"/releases/tags/{version}",
        headers={"Authorization": f"Bearer {os.environ['GH_TOKEN']}"},
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            published = json.load(response)["published_at"]
    except urllib.error.HTTPError as e:
        if e.code == 404:
            print(f"::warning::No GitHub release {version}, so its rollout waits.")
            return None
        raise
    return datetime.now(timezone.utc) - datetime.fromisoformat(
        published.replace("Z", "+00:00")
    )


def call(method, path, body=None, content_type="application/json"):
    if body is not None and not isinstance(body, bytes):
        body = json.dumps(body).encode()
    request = urllib.request.Request(
        API + path,
        data=body if body is not None else (b"" if method == "POST" else None),
        method=method,
        headers={
            "Authorization": f"Bearer {os.environ['PLAY_TOKEN']}",
            "Content-Type": content_type,
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=600) as response:
            return json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as e:
        sys.exit(f"::error::Play refused {method} {path}: {e.read().decode()}")


def describe(releases):
    return ", ".join(
        f"{r.get('name')} {r['status']}"
        + (f" {r['userFraction']:.0%}" if "userFraction" in r else "")
        for r in releases
    )


def load_listings(directory="fastlane/metadata/android"):
    """Reads Play Store listing texts from a fastlane metadata directory."""
    root = Path(directory)
    if not root.is_dir():
        raise ValueError(f"Metadata directory not found: {directory}")
    listings = {}
    for lang_dir in sorted(p for p in root.iterdir() if p.is_dir()):
        entry = {"language": lang_dir.name}
        for field, (filename, limit) in LISTING_LIMITS.items():
            path = lang_dir / filename
            if not path.is_file():
                raise ValueError(f"Missing {path}")
            text = path.read_text(encoding="utf-8").strip()
            if not text:
                raise ValueError(f"Empty {path}")
            if len(text) > limit:
                raise ValueError(f"{path} is {len(text)} chars (max {limit})")
            entry[field] = text
        listings[lang_dir.name] = entry
    if not listings:
        raise ValueError(f"No locale folders found in {directory}")
    return listings


def changed_listings(current, desired):
    """Listings in [desired] that differ from [current], preserving extra fields
    such as an existing promo video URL."""
    by_lang = {item["language"]: item for item in current if "language" in item}
    updates = []
    for lang, want in sorted(desired.items()):
        existing = by_lang.get(lang, {})
        diffs = [
            field
            for field in LISTING_LIMITS
            if existing.get(field, "").strip() != want[field]
        ]
        if diffs:
            updates.append(({**existing, **want}, diffs))
    return updates


def load_images(directory, language):
    """The pictures of a listing by kind. A kind without files is left out."""
    images = {}
    for kind, (pattern, least, most) in LISTING_IMAGES.items():
        files = sorted((Path(directory) / language).glob(pattern))
        if files and not least <= len(files) <= most:
            raise ValueError(f"{language} has {len(files)} {kind} ({least} to {most})")
        if files:
            images[kind] = [file.read_bytes() for file in files]
    return images


def same_images(current, desired):
    """Whether Play has exactly the pictures in [desired], in the same order."""
    return [image.get("sha256") for image in current] == [
        hashlib.sha256(image).hexdigest() for image in desired
    ]


def main(command, *args):
    if command == "listings":
        directory = args[0] if args else "fastlane/metadata/android"
        desired = load_listings(directory)
        edit = f"{APP}/edits/{call('POST', f'{APP}/edits')['id']}"
        current = call("GET", f"{edit}/listings").get("listings", [])
        updates = changed_listings(current, desired)
        images = [
            (f"{edit}/listings/{lang}/{kind}", lang, kind, files)
            for lang in desired
            for kind, files in load_images(directory, lang).items()
        ]
        images = [
            image
            for image in images
            if not same_images(call("GET", image[0]).get("images", []), image[3])
        ]
        if not updates and not images:
            print("Listings are already up to date.")
            return
        for body, diffs in updates:
            lang = body["language"]
            print(f"{lang}: updating {', '.join(diffs)}")
            call("PUT", f"{edit}/listings/{lang}", body)
        for path, lang, kind, files in images:
            print(f"{lang}: replacing {kind} ({len(files)})")
            call("DELETE", path)
            for file in files:
                call("POST", f"/upload{path}?uploadType=media", file, "image/png")
        call("POST", f"{edit}:validate")
        if os.environ.get("DRY_RUN") == "true":
            print("Dry run: Google accepts these listings, and nothing was published.")
            return
        call("POST", f"{edit}:commit")
        print("Listings updated.")
        return

    edit = f"{APP}/edits/{call('POST', f'{APP}/edits')['id']}"
    current = call("GET", f"{edit}/tracks/production").get("releases", [])
    print(f"Production now: {describe(current)}")

    if command == "publish":
        aab, version, track = args
        with open(aab, "rb") as file:
            bundle = call(
                "POST",
                f"/upload{edit}/bundles?uploadType=media",
                file.read(),
                "application/octet-stream",
            )
        new = {"name": version, "versionCodes": [str(bundle["versionCode"])]}
        tracks = {"internal": [with_share(new, 1)]}
        if track == "production":
            # Open testing too, so no track stays behind on old code or
            # permissions.
            tracks["beta"] = tracks["internal"]
            tracks["production"] = staged(current, new)
    else:
        releases = changed(current, args[0], age_on_github)
        if releases is None:
            if args[0] in ("show", "advance"):
                print("Nothing to change.")
                return
            hint = "" if any(is_rolling(r) for r in current) else " Use Play Console for a full release."
            sys.exit(f"::error::Nothing to {args[0]} ({describe(current)}).{hint}")
        tracks = {"production": releases}

    for name, releases in tracks.items():
        print(f"{name}: {describe(releases)}")
        body = {"track": name, "releases": releases}
        call("PUT", f"{edit}/tracks/{name}", body)
    call("POST", f"{edit}:validate")
    if os.environ.get("DRY_RUN") == "true":
        print("Dry run: Google accepts this, and nothing was published.")
        return
    call("POST", f"{edit}:commit")
    print("Published.")


if __name__ == "__main__":
    main(*sys.argv[1:])
