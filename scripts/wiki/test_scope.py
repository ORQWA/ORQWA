"""An application PR names its wiki branch in its description and leaves main's pointer alone."""

import unittest

from publish import SYNC_BRANCH
from scope import named_branches, scope


class NamedBranchTests(unittest.TestCase):
    def test_a_line_names_the_branch(self):
        self.assertEqual(named_branches("Summary.\n\nWiki: docs/reverse-courses\n"), ["docs/reverse-courses"])

    def test_code_formatting_and_repeats_are_allowed(self):
        self.assertEqual(named_branches("Wiki: `docs/a`\nWiki: docs/a\nWiki: docs/b\n"), ["docs/a", "docs/b"])

    def test_no_line_names_nothing(self):
        self.assertEqual(named_branches("See the wiki: it explains.\n"), [])
        self.assertEqual(named_branches(None), [])

    def test_only_preparation_branches_are_published(self):
        for name in ("master", "docs/../master", "docs/a..b", "docs/x.lock"):
            with self.assertRaises(ValueError, msg=name):
                named_branches(f"Wiki: {name}\n")

    def test_merged_descriptions_skip_what_a_pr_check_refuses(self):
        self.assertEqual(named_branches("Wiki: master\nWiki: docs/a\n", strict=False), ["docs/a"])


class ScopeTests(unittest.TestCase):
    def test_a_named_branch_needs_the_wiki_check(self):
        self.assertEqual(scope(["core/lib.rs"], "Wiki: docs/a", "feat/a"), (True, ["docs/a"]))

    def test_docs_need_it_too(self):
        self.assertEqual(scope(["docs/development.md"], "", "feat/a"), (True, []))

    def test_other_changes_skip_it(self):
        self.assertEqual(scope(["core/lib.rs", "app/main.gd"], "", "feat/a"), (False, []))

    def test_a_pr_must_not_move_the_pointer(self):
        with self.assertRaisesRegex(ValueError, "wiki pointer"):
            scope(["wiki", "core/lib.rs"], "Wiki: docs/a", "feat/a")

    def test_a_merged_prs_branch_is_not_reused(self):
        with self.assertRaisesRegex(ValueError, "new wiki branch"):
            scope(["core/lib.rs"], "Wiki: docs/a", "feat/b", taken=["docs/a"])

    def test_the_sync_pr_and_main_move_it(self):
        self.assertEqual(scope(["wiki"], "", SYNC_BRANCH), (True, []))
        self.assertEqual(scope(["wiki"], ""), (True, []))


if __name__ == "__main__":
    unittest.main()
