"""What the Wiki workflow has to do for a PR or a push to main, and which wiki branches it names.

An application PR names its prepared wiki branch in its description, on a line `Wiki: docs/<change>`,
instead of committing the wiki pointer: two PRs' pointers never merge, so every pair of PRs with
wiki edits conflicted (ADR 0046). Main's pointer moves only through the publisher's sync PR.
"""

import json
import os
import re
import subprocess
import sys

from publish import SYNC_BRANCH, GitHub

LINE = re.compile(r"^[ \t]*Wiki:[ \t]*`?([^`\s]+)`?[ \t]*$", re.M)
RELEVANT = re.compile(r"wiki|\.gitmodules|README\.md|docs/.+|scripts/wiki/.+|\.github/workflows/wiki\.yml")


def named_branches(text, strict=True):
    """The wiki preparation branches named on `Wiki:` lines, in order, each once.

    A name that is no preparation branch fails a PR's check; in merged PRs it is skipped.
    """
    branches = []
    for name in LINE.findall(text or ""):
        valid = subprocess.run(["git", "check-ref-format", "--branch", name], capture_output=True)
        if not name.startswith("docs/") or valid.returncode != 0:
            if strict:
                raise ValueError(f"Wiki: {name} is not a wiki preparation branch (docs/<change>)")
            print(f"Skipped 'Wiki: {name}': not a wiki preparation branch")
        elif name not in branches:
            branches.append(name)
    return branches


def scope(files, text, pull_request_head=None, taken=()):
    """Whether the wiki needs checking or publishing, and the branches named.

    `pull_request_head` is the PR's branch; a PR other than the sync PR must not move the pointer.
    `taken` are the branches merged PRs named: main publishes them while they exist, so a new
    change must not reuse one.
    """
    if pull_request_head is not None and pull_request_head != SYNC_BRANCH and "wiki" in files:
        raise ValueError(
            "This PR changes the wiki pointer. Undo it (git checkout origin/main -- wiki) and name "
            "the wiki branch in the PR description instead: a line 'Wiki: docs/<change>'."
        )
    branches = named_branches(text)
    for branch in branches:
        if branch in taken:
            raise ValueError(f"A merged PR already named {branch}: prepare this change on a new wiki branch")
    return bool(branches) or any(RELEVANT.fullmatch(name) for name in files), branches


def pages(api, endpoint):
    page = 1
    while True:
        items = api.request("GET", f"{endpoint}{'&' if '?' in endpoint else '?'}per_page=100&page={page}")
        yield from items
        if len(items) < 100:
            return
        page += 1


def recent_descriptions(api):
    """The descriptions of the PRs merged into main most recently.

    Not only the pushed commit's: GitHub keeps one pending run per concurrency group and cancels
    the others, so a run may have to publish what a cancelled one would have.
    """
    pulls = api.request("GET", "pulls?state=closed&base=main&sort=updated&direction=desc&per_page=30")
    return "\n".join(pr.get("body") or "" for pr in pulls if pr.get("merged_at"))


def unpublished(branches, remote):
    """The named branches still on the wiki remote: the publisher deletes those it published."""
    if not branches:
        return []
    heads = subprocess.check_output(["git", "ls-remote", "--heads", remote], text=True)
    present = {line.split("refs/heads/", 1)[1] for line in heads.splitlines() if "refs/heads/" in line}
    return [branch for branch in branches if branch in present]


def wiki_remote():
    return subprocess.check_output(
        ["git", "config", "-f", ".gitmodules", "--get", "submodule.wiki.url"], text=True
    ).strip()


def main():
    api = GitHub(os.environ["GITHUB_REPOSITORY"], os.environ["GH_TOKEN"])
    event_name = os.environ["GITHUB_EVENT_NAME"]
    with open(os.environ["GITHUB_EVENT_PATH"]) as file:
        event = json.load(file)
    if event_name == "pull_request":
        pr = event["pull_request"]
        files = [item["filename"] for item in pages(api, f"pulls/{pr['number']}/files")]
        taken = named_branches(recent_descriptions(api), strict=False)
        run, branches = scope(files, pr.get("body"), pr["head"]["ref"], taken)
    else:
        branches = unpublished(named_branches(recent_descriptions(api), strict=False), wiki_remote())
        run = True
        if event_name == "push" and set(event.get("before", "")) != {"0"}:
            compared = api.request("GET", f"compare/{event['before']}...{event['after']}")
            run, _ = scope([item["filename"] for item in compared.get("files", [])], "")
            run = run or bool(branches)
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        output.write(f"run={str(run).lower()}\nbranches={' '.join(branches)}\n")
    print(f"Wiki work: {run}; named branches: {' '.join(branches) or 'none'}")


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        print(f"::error::{error}")
        sys.exit(1)
