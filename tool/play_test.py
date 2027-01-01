"""What tool/play.py makes of the releases on production. tool/check.sh runs it."""

import hashlib
import tempfile
import unittest
from datetime import timedelta
from pathlib import Path
from unittest.mock import patch

import play
from play import changed, changed_listings, load_images, load_listings, same_images, staged

OLD = {"name": "1.0.0", "versionCodes": ["1"], "status": "completed"}
NEW = {"name": "1.1.0", "versionCodes": ["2"]}
ROLLING = {**NEW, "status": "inProgress", "userFraction": 0.2}
HALTED = {**ROLLING, "status": "halted"}


class AtOnceTest(unittest.TestCase):
    def test_everybody_gets_a_release_at_once(self):
        done = {**NEW, "status": "completed"}
        self.assertEqual(staged([OLD], NEW), [done])
        self.assertEqual(staged([{**ROLLING, "name": "1.0.5"}, OLD], NEW), [done])


@patch.object(play, "STEPS", play.GRADUAL)
class PlayTest(unittest.TestCase):
    def advance(self, release, **age):
        return changed([release, OLD], "advance", lambda _: timedelta(**age))

    def test_a_release_starts_small_and_the_others_keep_the_old_one(self):
        self.assertEqual(staged([OLD], NEW), [ROLLING, OLD])
        newer = {"name": "1.2.0", "versionCodes": ["3"]}
        self.assertEqual(
            staged([ROLLING, OLD], newer),
            [{**newer, "status": "inProgress", "userFraction": 0.2}, OLD],
        )

    def test_the_share_grows_with_the_age(self):
        self.assertIsNone(self.advance(ROLLING, hours=23))
        half = {**ROLLING, "userFraction": 0.5}
        self.assertEqual(self.advance(ROLLING, hours=25), [half, OLD])
        self.assertIsNone(self.advance(half, hours=71))
        self.assertEqual(self.advance(half, days=3), [{**NEW, "status": "completed"}])

    def test_only_a_person_restarts_a_halted_release(self):
        self.assertIsNone(self.advance(HALTED, days=9))
        self.assertEqual(changed([ROLLING, OLD], "halt", None), [HALTED, OLD])
        self.assertEqual(changed([HALTED, OLD], "resume", None), [ROLLING, OLD])

    def test_leaves_the_rest_alone(self):
        self.assertIsNone(changed([OLD], "complete", None))
        self.assertIsNone(changed([ROLLING, OLD], "show", None))
        # Halted in Play Console after everybody had it: the next one still
        # starts small.
        halted = {**OLD, "status": "halted"}
        self.assertIsNone(changed([halted], "advance", None))
        self.assertEqual(staged([halted], NEW), [ROLLING])
        # A staged draft saved in Play Console must not shadow the rolling one.
        draft = {**ROLLING, "status": "draft"}
        self.assertEqual(changed([draft, ROLLING, OLD], "halt", None), [HALTED, OLD])
        # release.yml has not finished it.
        self.assertIsNone(changed([ROLLING, OLD], "advance", lambda _: None))

    def test_loads_repo_fastlane_listings_within_play_limits(self):
        listings = load_listings("fastlane/metadata/android")
        self.assertEqual(set(listings), {"de-DE", "en-GB", "fr-FR", "nl-NL"})
        for entry in listings.values():
            self.assertTrue(entry["title"])
            self.assertTrue(entry["shortDescription"])
            self.assertTrue(entry["fullDescription"])

    def test_every_listing_has_its_pictures(self):
        for lang in load_listings("fastlane/metadata/android"):
            images = load_images("fastlane/metadata/android", lang)
            self.assertEqual({k: len(v) for k, v in images.items()}, {"phoneScreenshots": 6, "featureGraphic": 1})

    def test_uploads_pictures_only_when_they_or_their_order_changed(self):
        a, b = ({"sha256": hashlib.sha256(x).hexdigest()} for x in (b"a", b"b"))
        self.assertTrue(same_images([a, b], [b"a", b"b"]))
        self.assertFalse(same_images([b, a], [b"a", b"b"]))
        self.assertFalse(same_images([a], [b"a", b"b"]))
        self.assertFalse(same_images([], [b"a"]))

    def test_rejects_overlong_title(self):
        with tempfile.TemporaryDirectory() as tmp:
            lang = Path(tmp) / "en-GB"
            lang.mkdir()
            (lang / "title.txt").write_text("x" * 31, encoding="utf-8")
            (lang / "short_description.txt").write_text("short", encoding="utf-8")
            (lang / "full_description.txt").write_text("full", encoding="utf-8")
            with self.assertRaises(ValueError):
                load_listings(tmp)

    def test_changed_listings_skips_unchanged_and_preserves_video(self):
        desired = {
            "en-GB": {
                "language": "en-GB",
                "title": "Open Rain",
                "shortDescription": "Short",
                "fullDescription": "Updated full",
            },
            "nl-NL": {
                "language": "nl-NL",
                "title": "Open Rain",
                "shortDescription": "Kort",
                "fullDescription": "Gelijk",
            },
        }
        current = [
            {
                "language": "en-GB",
                "title": "Open Rain",
                "shortDescription": "Short",
                "fullDescription": "Old full",
                "video": "https://youtu.be/example",
            },
            {
                "language": "nl-NL",
                "title": "Open Rain",
                "shortDescription": "Kort",
                "fullDescription": "Gelijk\n",
            },
        ]
        updates = changed_listings(current, desired)
        self.assertEqual(len(updates), 1)
        body, diffs = updates[0]
        self.assertEqual(body["language"], "en-GB")
        self.assertEqual(body["video"], "https://youtu.be/example")
        self.assertEqual(diffs, ["fullDescription"])


if __name__ == "__main__":
    unittest.main()
