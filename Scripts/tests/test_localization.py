import os
import sys
import unittest
from collections import Counter

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import localization  # noqa: E402


class TestPlaceholders(unittest.TestCase):
    def test_reordered_positional_specifiers_match(self):
        self.assertEqual(localization.placeholders("%@ of %lld"), localization.placeholders("%2$lld / %1$@"))

    def test_changed_type_or_count_differs(self):
        self.assertNotEqual(localization.placeholders("%@ of %lld"), localization.placeholders("%@ / %@"))
        self.assertNotEqual(localization.placeholders("%lld cards"), localization.placeholders("cards"))

    def test_percent_sign_and_shortcut_token(self):
        self.assertEqual(localization.placeholders("%.0f%% total"), localization.placeholders("%.0f %%"))
        self.assertEqual(localization.placeholders("Open ${applicationName}"), Counter({"${applicationName}": 1}))


class TestRepositoryStrings(unittest.TestCase):
    """Fails when any string lacks one of the shipped languages, so the set cannot drift."""

    def test_every_catalog_string_is_translated_in_every_language(self):
        for path in localization.CATALOGS:
            with self.subTest(catalog=path):
                self.assertEqual(localization.check_catalog(path), [])

    def test_store_listing_is_complete_and_within_limits(self):
        self.assertEqual(localization.check_store_listing(), [])


if __name__ == "__main__":
    unittest.main()
