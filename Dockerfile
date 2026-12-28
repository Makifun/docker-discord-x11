# syntax=docker/dockerfile:1

FROM debian:bookworm-slim

ARG DISCORD_DOWNLOAD_URL="https://discord.com/api/download?platform=linux&format=deb"
ARG XPRA_APT_URL="https://xpra.org"
ARG XPRA_APT_SUITE="bookworm"

ENV DEBIAN_FRONTEND=noninteractive \
    HOME=/home/discord \
    XDG_RUNTIME_DIR=/run/user/1000 \
    XPRA_PORT=14500

COPY fetch_modules.py /usr/local/lib/fetch_modules.py

# Xpra packages are not recent enough in Debian bookworm; use xpra.org's repo.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      fonts-dejavu-core \
      libgl1 \
      pulseaudio \
      python3-brotli \
      tini \
      util-linux \
      xauth \
      xvfb \
 && echo "deb [trusted=yes] ${XPRA_APT_URL} ${XPRA_APT_SUITE} main" > /etc/apt/sources.list.d/xpra.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      xpra-server \
      xpra-x11 \
      xpra-codecs \
      xpra-html5 \
 && curl -fsSL "${DISCORD_DOWNLOAD_URL}" -o /tmp/discord.deb \
 && apt-get install -y --no-install-recommends /tmp/discord.deb \
 && rm -f /tmp/discord.deb \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd -g 1000 discord \
 && useradd -u 1000 -g 1000 -m -d /home/discord -s /bin/bash discord \
 && mkdir -p /run/user/1000 /home/discord/.config/pulse /tmp/.X11-unix \
 && chown -R discord:discord /home/discord /run/user/1000 \
 && chmod 700 /run/user/1000 \
 && chmod 1777 /tmp/.X11-unix \
 && printf '\n# Dummy audio sink for headless Discord\nload-module module-null-sink sink_name=dummy sink_properties=device.description=Dummy\nset-default-sink dummy\n' >> /etc/pulse/default.pa \
 && DISCORD_VERSION="$(dpkg-query -W -f='${Version}' discord)" \
 && python3 /usr/local/lib/fetch_modules.py "${DISCORD_VERSION}" /opt/discord-seed \
 && chmod -R a+rX /opt/discord-seed

COPY start.sh /usr/local/bin/start.sh
RUN chmod 0755 /usr/local/bin/start.sh

EXPOSE 14500

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s \
  CMD curl -fsS "http://127.0.0.1:${XPRA_PORT}/" >/dev/null || exit 1

ENTRYPOINT ["/usr/bin/tini", "-g", "-s", "--", "/usr/local/bin/start.sh"]
