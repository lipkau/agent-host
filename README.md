# agent-host

A container for running coding agents (Claude Code, Codex) on the NAS, with one folder per workspace.
The [docker.config](https://github.com/lipkau/docker.config) `agents` and `agents-code` stacks deploy it.

Everything runs as one user, `agent`, with:

- a private home (`700`);
- `~/workspaces/<name>` for each workspace in `AGENT_WORKSPACES`, with an `AGENTS.md` (and a `CLAUDE.md` link to it) naming the workspace's Paperless agent;
- the skills from `skills/`, linked for Claude Code and Codex;
- Claude Code and Codex, installed into the home on first start, updating themselves afterwards;
- with `AGENT_T3_SERVER=1`, the t3code server, started with the container (see [t3code server](#t3code-server));
- the home's own sync hook, run on start and daily (see [Sync hook](#sync-hook)).

Workspaces are separated by convention only.
Each `AGENTS.md` tells the agent to stay in its folder, and the `paperless` skill uses the token of the workspace it runs in.
Nothing stops an agent from reading another workspace's files or tokens.
The hard boundary is Paperless itself: agents can only ever see documents tagged for one of the agent users.

## Connecting

SSH accepts only the keys in `/config/authorized_keys`, as `agent`.
Password and root logins are disabled.
Sessions use the container's time zone and the `C.UTF-8` locale, whatever locale your SSH client sends.
In t3code, add one SSH environment: **Settings → Environments → Add environment → SSH**, `agent@<nas>:<port>`.
Then add each `~/workspaces/<name>` folder as a project.

The connection keeps working across image updates and container restarts: the app signs in over SSH, and t3code keeps the server's identity and sign-ins in `~/.t3` in the home.

Sign in to Claude Code and Codex once, over SSH:

```sh
ssh -p <port> agent@<nas>
claude    # then /login and follow the sign-in link
codex login --device-auth
```

## t3code server

Without `AGENT_T3_SERVER`, the first t3code app to connect after a restart starts the server, at the version that app ships with.
An app still on an older version can start an older server than the home ran before.
A running server also stays at its version until it stops, even after the app updates.

With `AGENT_T3_SERVER=1`, the container runs the server from its start, under t3code's own service launcher, the program `t3 service install` would run from a systemd unit.
Every app then connects to that server instead of starting its own.
To update it, update the server from the t3code app: the launcher downloads the new version into `~/.t3` and switches to it, and the next start keeps that version.
The first start installs the current t3code release with [t3.codes/install.sh](https://t3.codes/install.sh), and retries every minute while that fails.

When the container stops, the launcher shuts the server down first, which takes up to five seconds.
Keep Docker's stop timeout at its default of ten seconds or more.

The server listens on loopback only, so it is reachable only through an app's SSH tunnel.
Its log is `~/.t3/userdata/logs/boot-service.log`.

The container's health check covers the server too: Docker reports the container as unhealthy when the server stops answering for about a minute and a half, and as healthy again once it answers.
It only reports: nothing restarts the container.

## Paperless

Each workspace has a matching Paperless user `agent-<name>` that can only see documents tagged `agent:<name>`.
Put that user's API token in `~/.config/paperless/agent-<name>.token`:

```sh
ssh -p <port> agent@<nas> 'umask 077; cat > ~/.config/paperless/agent-health.token' < token-file
```

## PDFs

Pandoc and a headless Chromium build PDFs from Markdown or HTML in any workspace:

```sh
pandoc --standalone --embed-resources --css style.css letter.md -o letter.html
chromium-headless-shell --no-pdf-header-footer --print-to-pdf=letter.pdf letter.html
```

Pandoc can't write a PDF by itself here: the image has no LaTeX or other PDF engine.
Chromium's sandbox needs a seccomp profile that allows user namespaces, which docker.config's stacks set.

## Coding

The image includes `git`, `gh`, PowerShell (`pwsh`), Go, Deno, Ruby with Bundler, `make`, ShellCheck, a C/C++ compiler (`g++`) and `python3` with PyYAML and `venv`, plus the system libraries Playwright's Chromium needs and `libGL`, which the OpenCascade wheels behind build123d and CadQuery load even when they draw nothing.
For looking into files, ports and processes it has `file`, `xxd`, `column`, `ss` and `fuser`.
The compiler is for Python packages that publish no wheel for Linux, such as two of the packages Home Assistant's config check installs.
PyYAML is for the home.lab workspace's `standards/check.py`.
Deno is the JavaScript runtime `yt-dlp` needs to read YouTube.
The agent has no root, so it can't add system packages itself; Python projects install their dependencies into a virtual environment, which brings its own `pip`.
Ruby is Debian's, the series GitHub Pages builds Jekyll sites with (see the `Dockerfile`); RubyGems and Bundler install gems into `~/.local/share/gem` (`GEM_HOME`), so run a site's tools with `bundle exec`, for example `bundle exec jekyll serve`.
Playwright does not use the image's Chromium: each repo installs the one its Playwright version expects into the home, with `npx playwright install --only-shell chromium`.

Run coding work in a separate container from the document workspaces, with its own home and no Paperless tokens: code from repositories and their dependencies runs as `agent`, and can read everything that user can.
Leave `AGENT_WORKSPACES` empty there and clone repositories into the home.
Give it a GitHub credential limited to the repositories it works on, and its own `hostname`, which t3code shows as the environment's name.

There is no Docker in the container.
Never mount the Docker socket: it would give the agent root on the host.

## Configuration

| Variable              | Meaning                                                                                                                                    |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `AGENT_WORKSPACES`    | Optional. Workspace names, e.g. `health car`. Adding a name creates its folder on the next start; removing one leaves the folder in place. |
| `AGENT_UID`           | User and group ID of `agent`, default `2000`. Keep it fixed: it owns the files in the home.                                                |
| `PAPERLESS_URL`       | Written to `~/.config/paperless/url` if missing.                                                                                           |
| `AGENT_INSTALL_CLIS`  | `0` skips installing Claude Code and Codex.                                                                                                |
| `AGENT_T3_SERVER`     | `1` runs the t3code server from the container's start (see [t3code server](#t3code-server)). Default `0`.                                  |
| `AGENT_SYNC_INTERVAL` | Seconds between runs of the [sync hook](#sync-hook). Default `86400`, a day.                                                               |
| `TZ`                  | Time zone of the agent's sessions, e.g. `Europe/Berlin`, the default.                                                                      |

| Mount                          | Content                                                                                      |
| ------------------------------ | -------------------------------------------------------------------------------------------- |
| `/home`                        | The agent's home.                                                                            |
| `/etc/ssh/host_keys`           | SSH host keys, generated on first start.                                                     |
| `/config/authorized_keys`      | Public keys allowed to log in.                                                               |
| `/etc/agent-host/instructions` | Optional, read-only. `AGENTS.md` holds instructions for every agent on the host (see below). |

## Sync hook

The image runs `~/.config/agent-host/sync` as the agent if the file is executable: on start, then every `AGENT_SYNC_INTERVAL` seconds.
It keeps the home in step with something outside the image, such as skills and global instructions from a dotfiles repository.
The image ships no hook, so a home without one gets nothing.
The hook's output goes to the container log, prefixed with `sync:`.
A run that fails, or takes longer than an hour, is logged and tried again at the next interval.
When the container stops, a running hook gets `SIGTERM` and has until Docker's stop timeout to clean up.

The hook runs with a clean environment: `HOME`, `USER`, `LANG`, `TZ` and a `PATH` with `~/.local/bin`.
Anything it fetches needs a credential that works without a prompt, such as `gh auth setup-git` or a read-only deploy key in the home.

## Scratch files

Recreating the container, as every image update does, empties `/tmp`.
Claude Code's own temporary files, such as each session's scratchpad and the output of its background commands, are in `~/.cache/claude-tmp` instead, so a session you resume afterwards still has them.
The image removes a session's folder once nothing in it has changed for seven days.
It checks on start and then daily.

To keep them somewhere else, set `CLAUDE_CODE_TMPDIR` under `env` in `~/.claude/settings.json`; the image doesn't clean up there.
Everything else that uses `/tmp`, including `mktemp` and Codex, still loses its files with the container.

## Instructions

The home holds your own global instructions, the same as on any other machine: `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, for example linked from a dotfiles clone.
The image never touches them; a [sync hook](#sync-hook) can keep them current.

For instructions about the host itself, such as which ports reach the LAN, mount a folder holding an `AGENTS.md` read-only at `/etc/agent-host/instructions`.
Both CLIs read it on top of your own, from their system-wide layers:

- Claude Code: `/etc/claude-code/CLAUDE.md`, a link to the file.
  A changed file reaches new sessions right away.
- Codex: `developer_instructions` in `/etc/codex/config.toml`, a copy of the file made on each start.
  A changed file needs a container restart.
  A `developer_instructions` in `~/.codex/config.toml` replaces it.

Mount the folder rather than the file: a mount of a single file keeps showing the old version after `git pull` replaces it.
Without the mount, the image removes both system files on start.

## Development

`make check` runs what CI runs: shellcheck, the `paperless` skill's tests, the image build and `tests/smoke.sh`.
`make lint` and `make test-paperless` need no Docker.

| Build                   | Image tags                          |
| ----------------------- | ----------------------------------- |
| Pull request            | `pr-<number>` and `sha-<commit>`    |
| Successful `main` build | `latest`, `main` and `sha-<commit>` |
| Versioned release       | `vX.Y.Z`, `X.Y.Z`, `X.Y` and `X`    |

CI automatically releases shipped changes once they have explicit compatibility labels.
It promotes the digest already built on `main`.
The two exact version tags keep that digest.
Preview images are eligible for deletion seven days after publication.
The next successful daily cleanup removes them.
See [Contributing](CONTRIBUTING.md) for labels and recovery.

CI builds and pushes the image with the shared [container-image](https://github.com/lipkau/gh-tools/tree/main/actions/container-image) action, which sets these tags.
It first loads the image into the runner's Docker, runs `tests/smoke.sh` and fails on fixable critical vulnerabilities (Trivy), and pushes only after both pass.
CI also lints the workflows (jactionlint, zizmor), the shell scripts (shellcheck) and the Markdown (`npm run lint`, Biome).
Published images carry provenance and an SBOM.
Renovate proposes updates to the base image, tools and actions.
docker.config pins and deploys the versioned image.
