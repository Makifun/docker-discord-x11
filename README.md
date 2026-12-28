# docker-discord-x11

Run the official Discord Linux desktop client in a headless container using
**Xvfb + Xpra** (no VNC), with a built-in HTML5 client.

Discord Desktop is still an Electron GUI and needs a display. Xvfb provides a
virtual display and Xpra serves the Discord window to a browser or a native
Xpra client, encoding only the window while a client is connected.

## Image

```
ghcr.io/makifun/docker-discord-x11:latest
```

Built for `linux/amd64`. Discord's Linux `.deb` is downloaded at build time
from Discord's stable channel.

## Usage

```sh
docker run --rm \
  -p 14500:14500 \
  --shm-size=512m \
  -v discord-config:/home/discord/.config/discord \
  ghcr.io/makifun/docker-discord-x11:latest
```

Then open <http://localhost:14500/> and log in to Discord.

For a native Xpra client instead of the browser: `xpra attach tcp://host:14500/`.

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `XPRA_PORT` | `14500` | Xpra HTTP/WebSocket and native TCP port |
| `XPRA_BIND` | `0.0.0.0:${XPRA_PORT}` | Full Xpra `--bind-tcp` value |
| `XPRA_PASSWORD` | unset | If set, enables Xpra `env` authentication (`XPRA_PASSWORD`) |
| `XVFB_SCREEN` | `1280x800x24` | Virtual screen geometry |
| `DISCORD_ARGS` | `--no-sandbox --disable-dev-shm-usage` | Arguments passed to `/usr/bin/discord` (`--disable-gpu` breaks Discord 1.0.177 startup) |
| `XPRA_EXTRA_ARGS` | unset | Additional Xpra arguments |

Audio input/output is disabled in Xpra. A PulseAudio null sink is started for
Discord so Electron sees a working audio backend without any host audio device.

## Kubernetes / drpp / drps

The container runs as root only long enough to prepare `/run/user/1000` and the
profile mount, then drops Discord and Xpra to UID/GID `1000` (`discord`). This
matches the `DRPP_UID=1000` / `DRPS_UID=1000` sidecars:

- Mount the same `emptyDir` at `/run/user/1000` in the Discord container and
  `/run/app` in the `drpp`/`drps` sidecars. Discord creates
  `/run/user/1000/discord-ipc-0` there.
- Mount the persistent Discord profile at `/home/discord/.config/discord`.
- Mount a memory-backed `emptyDir` at `/dev/shm` (512Mi is plenty).
- Expose port `14500` through the Service and route it behind Authentik and a
  CiliumNetworkPolicy, as with the old kasmcord setup.
- Put a TCP `livenessProbe` on port `14500`.

The start script clears Chromium caches (`Cache`, `Code Cache`, `GPUCache`,
etc.) and seeds `settings.json` with `{"SKIP_HOST_UPDATE": true}` on a fresh
profile. It bootstraps the Discord host into the profile, then copies the
optional modules baked into `/opt/discord-seed` (`discord_krisp`,
`discord_rpc`, `discord_game_utils`, `discord_zstd`) that Discord 1.0.177
needs. This avoids host self-updates inside the running container and makes
fresh profiles start reliably.

Mount a memory-backed `/dev/shm` of 512Mi as a safety margin. The default
`DISCORD_ARGS` includes `--disable-dev-shm-usage`, so Chromium puts shared
memory under `/tmp` instead of `/dev/shm`; without it the Discord 1.0.177
renderer crashes or hangs at "Starting..." while loading the web client.

## GitHub Actions

`.github/workflows/release.yml` builds and pushes the image to GHCR on version
tags (`v*.*.*`) and on manual `workflow_dispatch`, with a signed build
provenance attestation.
