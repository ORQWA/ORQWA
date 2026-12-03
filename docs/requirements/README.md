# Requirements

Each new requirement is a file of its own here, `R<n>.md`, so parallel PRs don't conflict
([ADR 0046](../adr/0046-conflict-free-prs.md)). The earlier ones, up to R319, stay in
[REQUIREMENTS.md](../REQUIREMENTS.md), except R316 and R318, which are here.

The rules are the same as before: requirement IDs are referenced from code, tests and ADRs, and
the list is append-only. A requirement is never reworded or renumbered; a change is a new
requirement that says what it supersedes, and the old one only gets a short pointer.

## Adding one

1. Run `scripts/next-requirement.sh` on the host for the ID. It takes one past the highest ID on
   `main`, in your checkout and in every open PR, so two PRs don't take the same one.
2. Write `docs/requirements/R<n>.md`:

   ```markdown
   # R<n>: <topic, as the section heading in REQUIREMENTS.md was>

   Extends R282 (2026-12-03): what the rider can do, and what ORQWA guarantees.
   ```

   Several related requirements are several files, each naming the others it builds on.

If two PRs still take the same ID, the second to merge shows a conflict on `R<n>.md`: run the
script again and rename the file and its references in that PR. `scripts/checks/requirements.py`
checks the files' names and headings and that REQUIREMENTS.md takes no new IDs.
