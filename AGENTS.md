# Working on agent-host

This image runs coding agents for several workspaces in one container, as one user, `agent`, with one folder per workspace.
Workspaces are separated by convention: each `AGENTS.md` keeps the agent in its folder, and the `paperless` skill picks the token of the workspace it runs in.
Keep these intact:

- Keep the home at mode `700` and every token out of command lines, environment variables and logs.
- Never give the agent sudo, setuid helpers, or the Docker socket.
  The container runs with `no-new-privileges`.
- Never run coding work in a container that holds Paperless tokens.
  Coding hosts are separate containers of this image.
- `provision-user` runs on every start.
  It must only add what is missing and never overwrite files the user may have changed, including the global instruction files in the home.
  Host instructions from `/etc/agent-host/instructions` go only into the CLIs' system-wide files under `/etc`.
- Keep UIDs, mount paths and environment variable names stable: docker.config and the data on the NAS depend on them.

Add a check to `tests/smoke.sh` for any behavior change, then run `make check` before finishing.
It runs shellcheck and the `paperless` skill's tests, builds the image and runs the smoke test, the same as CI.
`make lint` and `make test-paperless` need no Docker; the latter runs `skills/paperless/paperless.sh` against a stub server, so test changes to that script there.

For PRs that affect the shipped image, explain the compatibility impact and apply exactly one release label.
If the level is unclear, leave the PR unlabeled and ask.
See [Contributing](CONTRIBUTING.md) for the label choices and recovery steps.
