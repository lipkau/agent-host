# Working on agent-host

This image runs coding agents for several workspaces in one container. Its purpose is keeping those workspaces apart, so treat the separation as the contract:

- Keep every workspace home at mode `700` and every token out of command lines, environment variables and logs. `ps` shows every user's command lines.
- Never give workspace users sudo, setuid helpers, or the Docker socket. The container runs with `no-new-privileges`.
- `provision-user` runs on every start. It must only add what is missing and never overwrite files a user may have changed.
- Keep UIDs, mount paths and environment variable names stable: home.lab and the data on the NAS depend on them.

Add a check to `tests/smoke.sh` for any behavior change, then run it before finishing:

```sh
shellcheck -x rootfs/usr/local/sbin/agent-host-init rootfs/usr/local/lib/agent-host/provision-user skills/*/*.sh tests/*.sh
docker build -t agent-host:test . && tests/smoke.sh agent-host:test
```
