"""New requirements go to files of their own; the closed list takes none."""

import tempfile
import unittest
from pathlib import Path

from requirements import LAST_IN_LIST, check

LISTED = f"| ID | Requirement |\n|---|---|\n| R1 | First. |\n| R{LAST_IN_LIST} | Last listed. |\n"


class RequirementTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        (self.root / "docs" / "requirements").mkdir(parents=True)
        self.listed(LISTED)
        self.file("README.md", "# Requirements\n")

    def tearDown(self):
        self.directory.cleanup()

    def listed(self, text):
        (self.root / "docs" / "REQUIREMENTS.md").write_text(text)

    def file(self, name, text):
        (self.root / "docs" / "requirements" / name).write_text(text)

    def test_a_requirement_file_after_the_list_passes(self):
        self.file(f"R{LAST_IN_LIST + 1}.md", f"# R{LAST_IN_LIST + 1}: Topic\n\nExtends R1: more.\n")
        self.assertEqual(check(self.root), [])

    def test_the_list_takes_no_new_requirement(self):
        self.listed(LISTED + f"| R{LAST_IN_LIST + 1} | Appended. |\n")
        self.assertEqual(len(check(self.root)), 1)

    def test_an_id_the_list_skipped_can_be_a_file(self):
        self.file(f"R{LAST_IN_LIST - 1}.md", f"# R{LAST_IN_LIST - 1}: Topic\n\nTaken by an open PR.\n")
        self.assertEqual(check(self.root), [])

    def test_a_file_cannot_take_a_listed_id(self):
        self.file(f"R{LAST_IN_LIST}.md", f"# R{LAST_IN_LIST}: Topic\n\nAgain.\n")
        self.assertEqual(len(check(self.root)), 1)

    def test_the_heading_names_the_files_id(self):
        self.file(f"R{LAST_IN_LIST + 1}.md", f"# R{LAST_IN_LIST + 2}: Topic\n\nText.\n")
        self.assertEqual(len(check(self.root)), 1)

    def test_a_file_needs_its_requirement(self):
        self.file(f"R{LAST_IN_LIST + 1}.md", f"# R{LAST_IN_LIST + 1}: Topic\n\n")
        self.assertEqual(len(check(self.root)), 1)

    def test_other_names_are_refused(self):
        self.file("world-pages.md", "# R999: Topic\n\nText.\n")
        self.assertEqual(len(check(self.root)), 1)


if __name__ == "__main__":
    unittest.main()
