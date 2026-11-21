# Working on agent-host

This image runs coding agents for several workspaces in one container, as one user, `agent`, with one folder per workspace. Workspaces are separated by convention: each `AGENTS.md` keeps the agent in its folder, and the `paperless` skill picks the token of the workspace it runs in. Keep these intact:

- Keep the home at mode `700` and every token out of command lines, environment variables and logs.
- Never give the agent sudo, setuid helpers, or the Docker socket. The container runs with `no-new-privileges`.
- Never run coding work in a container that holds Paperless tokens. Coding hosts are separate containers of this image.
- `provision-user` runs on every start. It must only add what is missing and never overwrite files the user may have changed. The one exception is the global instruction files when a deployment mounts `/etc/agent-host/instructions`: those become links to the mount, and a file in the way is moved aside, never deleted.
- Keep UIDs, mount paths and environment variable names stable: docker.config and the data on the NAS depend on them.

Add a check to `tests/smoke.sh` for any behavior change, then run `make check` before finishing. It runs shellcheck, builds the image and runs the smoke test, the same as CI. `make lint` alone needs no Docker.

Images are only published here; docker.config pins and deploys them. CI releases every push to `main` that changes the image, as a patch unless a pull request merged since the last release has the `release:minor` or `release:major` label. Label a pull request that adds a feature `release:minor`, and one that breaks docker.config's setup (mounts, UIDs, variable names) `release:major`.
