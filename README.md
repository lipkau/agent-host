# agent-host

A container for running coding agents (Claude Code, Codex) on the NAS, with one folder per workspace. The [docker.config](https://github.com/lipkau/docker.config) `agents` and `agents-code` stacks deploy it.

Everything runs as one user, `agent`, with:

- a private home (`700`);
- `~/workspaces/<name>` for each workspace in `AGENT_WORKSPACES`, with an `AGENTS.md` (and a `CLAUDE.md` link to it) naming the workspace's Paperless agent;
- the skills from `skills/`, linked for Claude Code and Codex;
- Claude Code and Codex, installed into the home on first start, updating themselves afterwards.

Workspaces are separated by convention only. Each `AGENTS.md` tells the agent to stay in its folder, and the `paperless` skill uses the token of the workspace it runs in. Nothing stops an agent from reading another workspace's files or tokens. The hard boundary is Paperless itself: agents can only ever see documents tagged for one of the agent users.

## Connecting

SSH accepts only the keys in `/config/authorized_keys`, as `agent`. Password and root logins are disabled. In t3code, add one SSH environment: **Settings → Environments → Add environment → SSH**, `agent@<nas>:<port>`. Then add each `~/workspaces/<name>` folder as a project.

Sign in to Claude Code and Codex once, over SSH:

```sh
ssh -p 2222 agent@192.168.111.200
claude    # then /login and follow the sign-in link
codex login --device-auth
```

## Paperless

Each workspace has a matching Paperless user `agent-<name>` that can only see documents tagged `agent:<name>`. Put that user's API token in `~/.config/paperless/agent-<name>.token`:

```sh
ssh -p 2222 agent@192.168.111.200 'umask 077; cat > ~/.config/paperless/agent-health.token' < token-file
```

## Coding

The image includes `git`, `gh`, PowerShell 7 (`pwsh`), a C/C++ compiler (`g++`) and PyYAML for `python3`, plus the system libraries Playwright's Chromium needs. The compiler is for Python packages that publish no wheel for Linux, such as two of the packages Home Assistant's config check installs. PyYAML is for the home.lab workspace's `standards/check.py`. The agent has no root and the image has no `pip`, so it can't install either itself. The image ships no browser: each repo installs the one its Playwright version expects into the home, with `npx playwright install --only-shell chromium`. Run coding work in a separate container from the document workspaces, with its own home and no Paperless tokens: code from repositories and their dependencies runs as `agent`, and can read everything that user can. Leave `AGENT_WORKSPACES` empty there and clone repositories into the home. Give it a GitHub credential limited to the repositories it works on, and its own `hostname`, which t3code shows as the environment's name.

There is no Docker in the container. Never mount the Docker socket: it would give the agent root on the host.

## Configuration

| Variable             | Meaning                                                                                                                                    |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `AGENT_WORKSPACES`   | Optional. Workspace names, e.g. `health car`. Adding a name creates its folder on the next start; removing one leaves the folder in place. |
| `AGENT_UID`          | User and group ID of `agent`, default `2000`. Keep it fixed: it owns the files in the home.                                                |
| `PAPERLESS_URL`      | Written to `~/.config/paperless/url` if missing.                                                                                           |
| `AGENT_INSTALL_CLIS` | `0` skips installing Claude Code and Codex.                                                                                                |

| Mount                          | Content                                                                                      |
| ------------------------------ | -------------------------------------------------------------------------------------------- |
| `/home`                        | The agent's home.                                                                            |
| `/etc/ssh/host_keys`           | SSH host keys, generated on first start.                                                     |
| `/config/authorized_keys`      | Public keys allowed to log in.                                                               |
| `/etc/agent-host/instructions` | Optional, read-only. `AGENTS.md` holds instructions for every agent on the host (see below). |

## Instructions

The home holds your own global instructions, the same as on any other machine: `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, for example linked from a dotfiles clone. The image never touches them.

For instructions about the host itself, such as which ports reach the LAN, mount a folder holding an `AGENTS.md` read-only at `/etc/agent-host/instructions`. Both CLIs read it on top of your own, from their system-wide layers:

- Claude Code: `/etc/claude-code/CLAUDE.md`, a link to the file. A changed file reaches new sessions right away.
- Codex: `developer_instructions` in `/etc/codex/config.toml`, a copy of the file made on each start. A changed file needs a container restart. A `developer_instructions` in `~/.codex/config.toml` replaces it.

Mount the folder rather than the file: a mount of a single file keeps showing the old version after `git pull` replaces it. Without the mount, the image removes both system files on start.

## Development

`make check` runs what CI runs: shellcheck, the image build and `tests/smoke.sh`. `make lint` needs no Docker.

| Trigger                | Image tags                                                |
| ---------------------- | --------------------------------------------------------- |
| Pull request           | the branch name (`/` becomes `-`) and `sha-<short>`       |
| Push to `main`         | `main` and `sha-<short>`                                  |
| Tag `vX.Y.Z` on `main` | `X.Y.Z`, `X.Y`, `X`, `vX.Y.Z`, `sha-<short>` and `latest` |

Releases are automatic. When a push to `main` changes the image (`Dockerfile`, `.dockerignore`, `rootfs/`, `skills/` or `templates/`), CI creates the next `vX.Y.Z` tag and its GitHub release, then builds the tag. A release is a patch unless a pull request merged since the last one has the `release:minor` or `release:major` label. Pushing a `vX.Y.Z` tag by hand still releases that commit. If a release exists without its image, build it with `gh workflow run ci.yml --ref vX.Y.Z`.

CI builds and pushes the image with the shared [container-image](https://github.com/lipkau/gh-tools/tree/main/actions/container-image) action, which sets these tags. It first loads the image into the runner's Docker, runs `tests/smoke.sh` and fails on fixable critical vulnerabilities (Trivy), and pushes only after both pass. CI also lints the workflows (actionlint, zizmor), the shell scripts (shellcheck) and the Markdown (`npm run lint`, Biome). Published images carry provenance and an SBOM. Renovate keeps the base image and actions pinned and current, and waits 3 days after each release before proposing it. docker.config pins a release and deploys it; this repo never deploys.
