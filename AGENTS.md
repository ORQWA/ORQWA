# Agent instructions

Read and follow [CLAUDE.md](CLAUDE.md) before working. Its architecture, container-only tooling,
testing and documentation rules apply to every AI agent.

Always work in a separate Git worktree and task branch, including an independent wiki checkout.
Do not implement changes in the user's existing workspace or mix unrelated tasks into a PR.

Application usage documentation is maintained in the `wiki/` Git submodule. Keep it focused on
usage guides: setup, controls, settings, rider workflows and troubleshooting. Update affected
guides, navigation and screenshots in the same session when those user tasks change.
Do not add implementation explanations, scenery feature descriptions, rendering or map-data
limitations, visual bug-fix notes, per-PR summaries or scenery regeneration notices. A visual
feature addition or internal change is not a reason to edit the wiki: update it only when a
rider's setup, controls, settings, workflow or troubleshooting instructions change. Keep road
surfaces, estimated widths, scenery generation, technical details, validation and review images
in the application repository and PR instead. The general documentation-update rule does not
override this wiki scope; do not invent a usage-guide section to satisfy it.
Keep developer documentation, requirements, roadmap, ADRs and credits current too.

- Run `make wiki-init` before reading/editing the wiki. Preserve all local changes.
- Create or resume a wiki documentation branch before editing, a new one per change, from the
  published wiki (`origin/HEAD`); do not work on a detached HEAD.
- Run `make wiki-prepare BRANCH=docs/<change>` to validate, commit and push the wiki branch.
  Name it in the application PR's description on a line `Wiki: docs/<change>` and include the
  wiki comparison link. Never commit the `wiki` pointer: two PRs' pointers never merge
  ([ADR 0046](docs/adr/0046-conflict-free-prs.md)).
  Do not stage unrelated application changes.
- Never push directly to the published wiki branch. GitHub Actions publishes the named branch
  after the application PR merges into `main`; the pointer then follows in a sync PR.
- If checks, access or publication fail, preserve prepared work and report the remaining action.
  Do not claim publication succeeded without checking the workflow result.

Setup and conflict recovery: [Usage wiki](docs/development.md#usage-wiki).
