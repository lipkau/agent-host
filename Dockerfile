# syntax=docker/dockerfile:1
FROM debian:13.7-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2

ARG NODE_VERSION=26.13.1
ARG NODE_SHA256=5c063e46bab0fbc1c17cc445d7ff129cbdcd0471be6ed83b6ab864f8143bc864

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash-completion ca-certificates curl git jq less libatomic1 openssh-server poppler-utils \
      procps python3 ripgrep tini tzdata unzip xz-utils \
 && rm -rf /var/lib/apt/lists/* \
 && rm -f /etc/ssh/ssh_host_*

# Node for Codex and the t3code server. Agent CLIs are installed per user at startup.
RUN curl -fsSLo /tmp/node.tar.xz "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz" \
 && echo "${NODE_SHA256}  /tmp/node.tar.xz" | sha256sum -c - \
 && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 --no-same-owner \
      --exclude='*.md' --exclude=LICENSE \
 && rm /tmp/node.tar.xz \
 && node --version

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
