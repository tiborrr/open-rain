#!/usr/bin/env python3
"""Publishes to Google Play, and rolls a production release out in steps.

    tool/play.py publish <aab> <version> <internal|production>
    tool/play.py rollout <show|advance|halt|resume|complete>

release.yml and rollout.yml run it; PLAY_TOKEN is a Google access token. With
DRY_RUN=true Google checks the change, but it is thrown away.

Everything happens in one Play "edit": all of it goes live, or nothing.
"""

import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

PACKAGE = "com.casteleijn.openrain"
API = "https://androidpublisher.googleapis.com"
APP = f"/androidpublisher/v3/applications/{PACKAGE}"

# How old a release must be for each share of the users. A new one starts with
# the first; the daily run of rollout.yml does the rest.
STEPS = [(timedelta(0), 0.2), (timedelta(days=1), 0.5), (timedelta(days=3), 1.0)]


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
    stays for the others. One that was still rolling out is replaced."""
    completed = [r for r in current if r["status"] == "completed"][:1]
    return [with_share(new, STEPS[0][1]), *completed]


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


def main(command, *args):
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
