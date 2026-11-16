# agent-host

A container for running coding agents (Claude Code, Codex) on the NAS, one Linux user per workspace. The [home.lab](https://github.com/lipkau/home.lab) `agents` stack deploys it.

Each workspace user gets:

- a private home (`700`): other workspaces can't read its files or its Paperless token;
- `~/workspace` with an `AGENTS.md` (and a `CLAUDE.md` link to it) naming its Paperless agent;
- the skills from `skills/`, linked for Claude Code and Codex;
- Claude Code and Codex, installed into the home on first start, updating themselves afterwards.

The user named in `AGENT_SHARED_OWNER` owns `/srv/shared`; every other workspace user can read it but not change it.

## Connecting

SSH accepts only the keys in `/config/authorized_keys`, for every workspace user. Password and root logins are disabled. In t3code, add one SSH environment per workspace: **Settings → Environments → Add environment → SSH**, `health@<nas>:<port>`, then open `~/workspace` as the project. t3code lists each environment under its workspace name (`health`, `car`, …): it names environments after `hostnamectl --pretty`, which the image answers with the workspace user. An environment added before 0.3.0 keeps the name `agent-host` until you remove it and add it again.

Each user signs in to Claude Code and Codex once, over SSH:

```sh
ssh -p 2222 health@192.168.111.200
claude    # follow the sign-in link
codex login --device-auth
```

## Paperless

Each workspace has a matching Paperless user `agent-<name>` that can only see documents tagged `agent:<name>`. Put that user's API token in the workspace's `~/.config/paperless/agent-<name>.token`, readable only by the workspace user:

```sh
ssh -p 2222 health@192.168.111.200 'umask 077; cat > ~/.config/paperless/agent-health.token' < token-file
```

## Configuration

| Variable | Meaning |
|---|---|
| `AGENT_USERS` | Required. `name:uid` pairs, e.g. `health:2001 car:2002`. Keep the UIDs fixed: they own the files in the homes. |
| `AGENT_GID` | Group ID of the shared `agents` group, default `2000`. |
| `AGENT_SHARED_OWNER` | The user who owns `/srv/shared`. |
| `PAPERLESS_URL` | Written to each new user's `~/.config/paperless/url`. |
| `AGENT_INSTALL_CLIS` | `0` skips installing Claude Code and Codex. |

| Mount | Content |
|---|---|
| `/home` | The workspace homes. |
| `/etc/ssh/host_keys` | SSH host keys, generated on first start. |
| `/config/authorized_keys` | Public keys allowed to log in. |
| `/srv/shared` | Optional shared documents. |

## Development

`make check` runs what CI runs: shellcheck, the image build and `tests/smoke.sh`. `make lint` needs no Docker.

| Trigger | Image tags |
|---|---|
| Pull request | the branch name (`/` becomes `-`) and `sha-<short>` |
| Push to `main` | `main` and `sha-<short>` |
| Tag `vX.Y.Z` on `main` | `X.Y.Z`, `X.Y`, `X` and `latest` |

CI also lints the workflows (actionlint, zizmor) and fails on fixable critical vulnerabilities (Trivy). Published images carry provenance and an SBOM. Renovate keeps the base image and actions pinned and current, and waits 3 days after each release before proposing it. home.lab pins a release and deploys it; this repo never deploys.
