#!/usr/bin/env sh
# Prints the next free requirement ID (docs/requirements/README.md): one past the highest on
# main, in this checkout and in every open PR, so parallel PRs don't take the same one.
# Runs on the host: it asks GitHub through the gh CLI and your credentials.
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
git -C "$root" fetch --quiet origin main

{
    git -C "$root" show origin/main:docs/REQUIREMENTS.md | sed -n 's/^| R\([0-9][0-9]*\) |.*/\1/p'
    git -C "$root" ls-tree --name-only origin/main docs/requirements/ |
        sed -n 's|^docs/requirements/R\([0-9][0-9]*\)\.md$|\1|p'
    ls "$root/docs/requirements" | sed -n 's/^R\([0-9][0-9]*\)\.md$/\1/p'
    gh pr list --repo ORQWA/ORQWA --state open --limit 200 --json files \
        --jq '.[].files[].path' | sed -n 's|^docs/requirements/R\([0-9][0-9]*\)\.md$|\1|p'
} | sort -n | tail -1 | awk '{ print "R" $1 + 1 }'
