"""What tool/play.py makes of the releases on production. tool/check.sh runs it."""

import unittest
from datetime import timedelta

from play import changed, staged

OLD = {"name": "1.0.0", "versionCodes": ["1"], "status": "completed"}
NEW = {"name": "1.1.0", "versionCodes": ["2"]}
ROLLING = {**NEW, "status": "inProgress", "userFraction": 0.2}
HALTED = {**ROLLING, "status": "halted"}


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


if __name__ == "__main__":
    unittest.main()
