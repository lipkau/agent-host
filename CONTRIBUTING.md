# Contributing

Run `make check` to lint the shell scripts, test the `paperless` skill, build the image and smoke-test it.
For changes to the workflows or Markdown, CI also runs jactionlint, zizmor and Biome.
Write Markdown with one sentence per line, so a diff shows the sentence that changed.

## Release classification

Changes to the paths that the `release-check` job in `.github/workflows/ci.yml` lists affect the shipped image.
Explain the compatibility impact in the PR and apply exactly one label.

| Label           | Use it for                                                                                             |
| --------------- | ------------------------------------------------------------------------------------------------------ |
| `release:patch` | Compatible fixes and maintenance, such as a tool's security patch                                      |
| `release:minor` | Compatible additions, such as shipping a new command                                                   |
| `release:major` | Changes that require an existing deployment to change, such as a new required mount or a different UID |

Renovate opens a PR for every update and enables auto-merge on the compatible ones, so GitHub merges them once `CI result` passes.
A rule in `renovate.json` labels a shipped update `release:patch`, which the release check reads on the PR.
The same rule gives the commit a `Release: patch` trailer, which classifies it if Renovate ever commits to `main` without a PR.

Review the diff when Renovate applies `release:review`.
Replace the marker with the level that fits the compatibility impact.
Leave the PR unlabeled and ask if the right level is unclear.

CI checks the labels on the PR and on `main`.
After correcting a rejected label, rerun the failed jobs.
If it blocks multiple merges, rerun the newest blocked `main` run after fixing the labels on the merged PRs.
Release retries reuse the existing version and digest.
