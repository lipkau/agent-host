# Working on agent-host

This image runs coding agents for several workspaces in one container. Its purpose is keeping those workspaces apart, so treat the separation as the contract:

- Keep every workspace home at mode `700` and every token out of command lines, environment variables and logs. `ps` shows every user's command lines.
- Never give workspace users sudo, setuid helpers, or the Docker socket. The container runs with `no-new-privileges`.
- `provision-user` runs on every start. It must only add what is missing and never overwrite files a user may have changed.
- Keep UIDs, mount paths and environment variable names stable: home.lab and the data on the NAS depend on them.

Add a check to `tests/smoke.sh` for any behavior change, then run `make check` before finishing. It runs shellcheck, builds the image and runs the smoke test, the same as CI. `make lint` alone needs no Docker.

Images are only published here; home.lab pins and deploys them. Release by tagging a commit on `main` as `vX.Y.Z`: that publishes `X.Y.Z`, `X.Y`, `X` and `latest`.
