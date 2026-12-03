# ADR 0046 — Parallel PRs that don't conflict

- Status: accepted
- Date: 2026-12-03

## Context

Every merge into `main` left the other open PRs conflicting, and each had to be merged with
`main` by hand again. In November 2026, branches had conflicts 20 times on the `wiki` submodule
pointer and 19 times on `docs/REQUIREMENTS.md`, far more than on any code.

- **REQUIREMENTS.md** grows only at its end. Two PRs that each add a requirement insert at the
  same place, so the second to merge always conflicts. Both also take "the next ID": 14 IDs in
  the file are used twice, and three more collisions turned up on one day.
- **The wiki pointer** (ADR 0015): each PR with usage changes pinned its own wiki commit. Any two
  of those commits have diverged, and Git cannot merge two pointers, so any two such PRs
  conflicted.

Git's `merge=union` attribute would merge appended lines, but GitHub ignores `.gitattributes`
merge drivers for its conflict check, the merge button and "Update branch". A bot that merged
`main` into every open PR after each merge would resolve the same conflicts again every time.
It would also need a personal token so that its pushes start CI, and it cannot update PRs from
forks.

## Decision

- **One file per requirement.** REQUIREMENTS.md is closed at R319; each new requirement is
  `docs/requirements/R<n>.md` (R316 and R318, taken by PRs open at the cut, are files too).
  Different files never conflict. `scripts/next-requirement.sh` takes one past the highest ID
  on `main` and in every open PR; if two PRs still take the same ID, GitHub shows a conflict on
  the file instead of keeping both. `scripts/checks/requirements.py` keeps the closed list
  closed and the files named and headed by their ID. The append-only rule is unchanged.
- **A PR names its wiki branch instead of pinning it.** The PR description carries a line
  `Wiki: docs/<change>`. The Wiki workflow checks that branch merged into the published wiki
  on the PR, so conflicts with published edits show before the merge. After the merge, it
  publishes every branch that recently merged PRs named and that still exists (the publisher
  deletes what it published). If GitHub cancels a pending run in the concurrency group, the
  next run publishes its branch. `main`'s pointer moves only through the publisher's sync PR;
  the PR check fails any other PR that changes it, and `.gitmodules` sets `ignore = all` so
  `git add -A` and `git commit -a` leave it alone.

## Consequences

- Reading all requirements now means the list and the folder. Code and docs still cite `R<n>`.
- The Wiki workflow runs a small scope job on every PR and push; the dev image is pulled only
  when there is wiki work. A PR description edited to name a branch reruns the check.
- After each usage change reaches `main`, the sync PR updates the pointer; merging it is never
  urgent and it never conflicts. Until then, `git clone --recurse-submodules` gets an older wiki,
  so wiki branches start from the published branch.
- A wiki branch name serves one change: the PR check refuses a name a merged PR used, since
  `main` would publish it while it exists.
- Open PRs at the cut moved their requirements into files and dropped their pointers.
