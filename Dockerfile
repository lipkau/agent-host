# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# Node's official image: Debian trixie with Node, so Renovate keeps both current through one pin.
FROM node:26.13.1-trixie-slim@sha256:abe7e5a82b61a8ef67b315b85497c9e65173387ccf2f4a029248184b8e020be5

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash-completion ca-certificates curl g++ git jq less libicu76 openssh-client openssh-server \
      poppler-utils procps python3 python3-yaml ripgrep tini tzdata unzip xz-utils \
 && rm -rf /var/lib/apt/lists/* \
 && rm -f /etc/ssh/ssh_host_*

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

# Coding tools, pinned by version and checksum. Renovate updates both pairs (see renovate.json).
# renovate: datasource=github-release-attachments depName=PowerShell/PowerShell
ARG PWSH_VERSION=v7.7.0
ARG PWSH_SHA256=c89d9c682d2c403dfe726f3df948e359675235a5bd6fab535776de69729ca0cb
# renovate: datasource=github-release-attachments depName=cli/cli
ARG GH_VERSION=v2.106.0
ARG GH_SHA256=a476449fa9625413c54a3734eded62e9e480e49f421ff08e7f3b3879c059a033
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
 && rm -f /tmp/pwsh.tar.gz /tmp/gh.tar.gz

COPY rootfs/ /
COPY skills/ /opt/agent-host/skills/
COPY templates/ /opt/agent-host/templates/
RUN chmod 755 /usr/local/sbin/agent-host-init /usr/local/lib/agent-host/provision-user \
      /opt/agent-host/skills/*/*.sh

ENV TZ=Europe/Berlin LANG=C.UTF-8
EXPOSE 22
HEALTHCHECK --interval=30s --timeout=5s --start-period=10m \
  CMD bash -c 'exec 3<>/dev/tcp/127.0.0.1/22'
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/sbin/agent-host-init"]
