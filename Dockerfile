# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# Node's official image: Debian trixie with Node, so Renovate keeps both current through one pin.
FROM node:26.15.1-trixie-slim@sha256:a74d637856659a6f5bb7e8e815a0c9c0be1901711ae0d0279c1e8a53e8d0c27e

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash-completion bsdextrautils ca-certificates curl file g++ git iproute2 jq less libicu76 make \
      openssh-client openssh-server poppler-utils procps psmisc python3 python3-venv python3-yaml ripgrep \
      shellcheck tini tzdata unzip xxd xz-utils \
 && rm -rf /var/lib/apt/lists/* \
 && rm -f /etc/ssh/ssh_host_*

# Ruby for Jekyll sites built for GitHub Pages. Trixie's default Ruby is 3.3, the series Pages runs.
# ruby-dev lets Bundler compile native gems; gems go into the home (GEM_HOME in /etc/security/pam_env.conf).
RUN apt-get update \
 && apt-get install -y --no-install-recommends ruby ruby-bundler ruby-dev \
 && rm -rf /var/lib/apt/lists/*

# libGL for OpenCascade-based CAD in Python (build123d, CadQuery): their OCP wheels link it even when
# nothing is drawn. libgl1 depends on Mesa, which also lets OpenGL render without a display.
RUN apt-get update \
 && apt-get install -y --no-install-recommends libgl1 \
 && rm -rf /var/lib/apt/lists/*

# Libraries and fonts Playwright's Chromium needs, from `playwright install-deps --dry-run chromium`.
# The agent has no root to install them. Each repo installs its own browser into the home, to match its Playwright version.
# Left out: xvfb and xfonts-scalable (headed mode only) and the CJK, Thai and Unifont fonts.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      fonts-freefont-ttf fonts-liberation fonts-noto-color-emoji libasound2t64 libatk-bridge2.0-0t64 \
      libatk1.0-0t64 libatspi2.0-0t64 libcairo2 libcups2t64 libdbus-1-3 libdrm2 libfontconfig1 \
      libfreetype6 libgbm1 libglib2.0-0t64 libnspr4 libnss3 libpango-1.0-0 libx11-6 libxcb1 \
      libxcomposite1 libxdamage1 libxext6 libxfixes3 libxkbcommon0 libxrandr2 \
 && rm -rf /var/lib/apt/lists/*

# Pandoc and a headless Chromium, which turn Markdown and HTML into PDFs in the document workspaces.
# The headless shell is 166 MB smaller than the full browser. Without recommended packages, Debian leaves out
# chromium-sandbox, a setuid helper: Chromium's sandbox uses user namespaces instead.
RUN apt-get update \
 && apt-get install -y --no-install-recommends chromium-headless-shell pandoc \
 && rm -rf /var/lib/apt/lists/*

# Coding tools, pinned by version and checksum. Renovate updates both pairs (see renovate.json).
# renovate: datasource=github-release-attachments depName=PowerShell/PowerShell
ARG PWSH_VERSION=v7.7.1
ARG PWSH_SHA256=a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb
# renovate: datasource=github-release-attachments depName=cli/cli
ARG GH_VERSION=v2.108.0
ARG GH_SHA256=09e70fd99387e52be0194131aafbac111d3404970ccc0a936f77654bba5f691e
# Deno: the JavaScript runtime yt-dlp needs for YouTube, which no longer serves most formats without one.
# renovate: datasource=github-release-attachments depName=denoland/deno
ARG DENO_VERSION=v2.9.10
ARG DENO_SHA256=8ce63c0f2940d01c56d01c24669876398f2308ace98791f0648e882e09cb2b63
RUN curl -fsSL -o /tmp/pwsh.tar.gz \
      "https://github.com/PowerShell/PowerShell/releases/download/${PWSH_VERSION}/powershell-${PWSH_VERSION#v}-linux-x64.tar.gz" \
 && echo "${PWSH_SHA256}  /tmp/pwsh.tar.gz" | sha256sum -c - \
 && mkdir -p /opt/microsoft/powershell/7 \
 && tar -xzf /tmp/pwsh.tar.gz -C /opt/microsoft/powershell/7 \
 && chmod 755 /opt/microsoft/powershell/7/pwsh \
 && ln -s /opt/microsoft/powershell/7/pwsh /usr/local/bin/pwsh \
 && curl -fsSL -o /tmp/gh.tar.gz \
      "https://github.com/cli/cli/releases/download/${GH_VERSION}/gh_${GH_VERSION#v}_linux_amd64.tar.gz" \
 && echo "${GH_SHA256}  /tmp/gh.tar.gz" | sha256sum -c - \
 && tar -xzf /tmp/gh.tar.gz -C /usr/local --strip-components=1 --wildcards '*/bin/gh' \
 && curl -fsSL -o /tmp/deno.zip \
      "https://github.com/denoland/deno/releases/download/${DENO_VERSION}/deno-x86_64-unknown-linux-gnu.zip" \
 && echo "${DENO_SHA256}  /tmp/deno.zip" | sha256sum -c - \
 && unzip -q /tmp/deno.zip deno -d /usr/local/bin \
 && chmod 755 /usr/local/bin/deno \
 && rm -f /tmp/pwsh.tar.gz /tmp/gh.tar.gz /tmp/deno.zip

# Go from the official image, so Renovate moves its tag and digest together; Go publishes no checksums Renovate reads.
# Linked into /usr/local/bin because SSH sessions don't get the image's ENV PATH.
COPY --from=golang:1.27.5-trixie@sha256:9e90ede802d84ae4c908cea5ebd9751386bd5c925d94e51c45b38844341e4e50 /usr/local/go /usr/local/go
RUN ln -s /usr/local/go/bin/go /usr/local/go/bin/gofmt /usr/local/bin/

COPY rootfs/ /
COPY skills/ /opt/agent-host/skills/
COPY templates/ /opt/agent-host/templates/
RUN chmod 755 /usr/local/sbin/agent-host-init /usr/local/lib/agent-host/provision-user \
      /usr/local/lib/agent-host/install-clis /usr/local/lib/agent-host/t3-server /usr/local/lib/agent-host/sync-loop \
      /opt/agent-host/skills/*/*.sh

ENV TZ=Europe/Berlin LANG=C.UTF-8
EXPOSE 22
# With AGENT_T3_SERVER=1, a t3code server that accepts connections but never answers is down. The generous limits keep a busy host
# from failing it, and the start period covers the server's first download; the first success ends it.
HEALTHCHECK --interval=30s --timeout=15s --start-period=10m \
  CMD bash -c 'exec 3<>/dev/tcp/127.0.0.1/22 && { [[ ${AGENT_T3_SERVER:-0} != 1 ]] || \
    curl -fsS -o /dev/null --max-time 10 http://127.0.0.1:3773/; }'
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/sbin/agent-host-init"]
