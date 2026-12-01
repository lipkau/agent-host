# Contributing

Run `make check` to lint the shell scripts, build the image and smoke-test it. For changes to
the workflows or Markdown, CI also runs jactionlint, zizmor and Biome.

## Release classification

Changes to `Dockerfile`, `.dockerignore`, `rootfs/`, `skills/` or `templates/` affect the
shipped image. Explain the compatibility impact in the PR and apply exactly one label.

| Label           | Use it for                                                                                             |
| --------------- | ------------------------------------------------------------------------------------------------------ |
| `release:patch` | Compatible fixes and maintenance, such as a tool's security patch                                      |
| `release:minor` | Compatible additions, such as shipping a new command                                                   |
| `release:major` | Changes that require an existing deployment to change, such as a new required mount or a different UID |

Review the diff when Renovate applies `release:review`. Replace the marker with the level
that fits the compatibility impact. Leave the PR unlabeled and ask if the right level is unclear.

CI checks the labels on the PR and on `main`. After correcting a rejected label, rerun the
failed jobs. If it blocks multiple merges, rerun the newest blocked `main` run after fixing
the labels on the merged PRs. Release retries reuse the existing version and digest.
