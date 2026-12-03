"""Check the requirement files: REQUIREMENTS.md stays closed, docs/requirements holds the rest."""

import re
import sys
from pathlib import Path

# The highest ID REQUIREMENTS.md holds. It takes no more: every new requirement is a file of its
# own (ADR 0046), also those that PRs open at the cut had taken below it.
LAST_IN_LIST = 319
ROW = re.compile(r"^\| R(\d+) \|", re.M)
NAME = re.compile(r"R(\d+)\.md")
HEADING = re.compile(r"# R(\d+): \S")


def check(root):
    docs = Path(root) / "docs"
    errors = []
    listed = {int(n) for n in ROW.findall((docs / "REQUIREMENTS.md").read_text())}
    for number in sorted(n for n in listed if n > LAST_IN_LIST):
        errors.append(f"docs/REQUIREMENTS.md: R{number} belongs in docs/requirements/R{number}.md")
    for path in sorted((docs / "requirements").iterdir()):
        name = f"docs/requirements/{path.name}"
        if path.name == "README.md":
            continue
        match = NAME.fullmatch(path.name)
        if not match:
            errors.append(f"{name}: name requirement files R<n>.md")
            continue
        number = int(match.group(1))
        if number in listed:
            errors.append(f"{name}: R{number} is in docs/REQUIREMENTS.md already")
        lines = path.read_text().splitlines()
        heading = HEADING.match(lines[0]) if lines else None
        if not heading or int(heading.group(1)) != number:
            errors.append(f"{name}: start with '# R{number}: <topic>'")
        elif not any(line.strip() for line in lines[1:]):
            errors.append(f"{name}: the requirement itself is missing")
    return errors


if __name__ == "__main__":
    failures = check(Path(__file__).resolve().parents[2])
    if failures:
        print("\n".join(failures), file=sys.stderr)
        sys.exit(1)
    print("Requirement files checked.")
