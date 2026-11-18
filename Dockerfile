# syntax=docker/dockerfile:1@sha256:4edf897a3ffa55b89f906fc8cc78afdb3f1834cc9c7083565e611a8a7d5fe99e
# Node's official image: Debian trixie with Node, so Renovate keeps both current through one pin.
FROM node:26.13.1-trixie-slim@sha256:e6bedef217677b276c591795e169840edd9096dbf13f29df8ef8d1856b8820bc

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bash-completion ca-certificates curl git jq less openssh-server poppler-utils \
      procps python3 ripgrep tini tzdata unzip xz-utils \
 && rm -rf /var/lib/apt/lists/* \
 && rm -f /etc/ssh/ssh_host_*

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
