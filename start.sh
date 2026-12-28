#!/bin/sh
set -eu

DISCORD_UID=1000
DISCORD_GID=1000
DISCORD_USER=discord
HOME_DIR=/home/discord
RUNTIME_DIR=/run/user/${DISCORD_UID}

XPRA_DISPLAY="${XPRA_DISPLAY:-:100}"
XPRA_PORT="${XPRA_PORT:-14500}"
XPRA_BIND="${XPRA_BIND:-0.0.0.0:${XPRA_PORT}}"
XVFB_SCREEN="${XVFB_SCREEN:-1280x800x24}"
DISCORD_ARGS="${DISCORD_ARGS:---no-sandbox --disable-dev-shm-usage}"

log() {
    printf '%s %s\n' "$(date -Iseconds)" "$*"
}

# The Kubernetes deployment mounts a shared emptyDir at /run/user/1000 and a
# PVC at /home/discord/.config/discord. Prepare both before dropping privileges.
mkdir -p "${HOME_DIR}/.config/discord" "${RUNTIME_DIR}" /tmp/.X11-unix
chmod 1777 /tmp/.X11-unix
if [ "$(stat -c '%u:%g' "${HOME_DIR}/.config/discord")" != "${DISCORD_UID}:${DISCORD_GID}" ]; then
    chown -R "${DISCORD_UID}:${DISCORD_GID}" "${HOME_DIR}/.config/discord"
fi
chown "${DISCORD_UID}:${DISCORD_GID}" "${HOME_DIR}" "${HOME_DIR}/.config" "${RUNTIME_DIR}"
chmod 700 "${RUNTIME_DIR}"

# Discord 1.0.x can hang on "Starting..." when it reuses stale Chromium
# caches. Clear them at start; keep profile data such as cookies and storage.
rm -rf \
    "${HOME_DIR}/.config/discord/Cache" \
    "${HOME_DIR}/.config/discord/Code Cache" \
    "${HOME_DIR}/.config/discord/GPUCache" \
    "${HOME_DIR}/.config/discord/GPUPersistentCache" \
    "${HOME_DIR}/.config/discord/DawnGraphiteCache" \
    "${HOME_DIR}/.config/discord/DawnWebGPUCache" \
    "${HOME_DIR}/.config/discord/blob_storage"

# SKIP_HOST_UPDATE stops Discord from replacing its host under the running
# container. It still downloads missing modules (including discord_krisp,
# which 1.0.177 needs to start) via the updater.
SETTINGS_FILE="${HOME_DIR}/.config/discord/settings.json"
if [ ! -s "${SETTINGS_FILE}" ]; then
    printf '%s\n' '{"SKIP_HOST_UPDATE": true}' > "${SETTINGS_FILE}"
    chown "${DISCORD_UID}:${DISCORD_GID}" "${SETTINGS_FILE}"
fi

run_as_discord() {
    setpriv --reuid="${DISCORD_USER}" --regid="${DISCORD_USER}" --init-groups -- "$@"
}

# Bootstrap the Discord host into a fresh profile before Xpra starts. The
# module seed in the image adds the optional modules that 1.0.177 needs.
if ! ls -d "${HOME_DIR}/.config/discord"/app-* >/dev/null 2>&1; then
    log "bootstrapping Discord host"
    if ! run_as_discord /usr/share/discord/updater_bootstrap --no-gui \
        "${HOME_DIR}/.config/discord" stable >/tmp/discord-bootstrap.log 2>&1; then
        log "warning: Discord bootstrap failed; see /tmp/discord-bootstrap.log"
    fi
fi

for app_dir in "${HOME_DIR}/.config/discord"/app-*; do
    [ -d "${app_dir}" ] || continue
    version="${app_dir##*/app-}"
    seed_dir="/opt/discord-seed/${version}/modules"
    [ -d "${seed_dir}" ] || continue
    mkdir -p "${app_dir}/modules"
    for src in "${seed_dir}"/*; do
        [ -d "${src}" ] || continue
        name="${src##*/}"
        if [ ! -d "${app_dir}/modules/${name}" ]; then
            cp -a "${src}" "${app_dir}/modules/"
            chown -R "${DISCORD_UID}:${DISCORD_GID}" "${app_dir}/modules/${name}"
        fi
    done
done

# No host audio device is available. PulseAudio with a null sink keeps Electron
# from having to fall back to a missing audio backend.
if ! run_as_discord pulseaudio --start --exit-idle-time=-1 >/dev/null 2>&1; then
    log "warning: pulseaudio failed to start; continuing without audio"
fi

# Auth is normally handled by the reverse proxy and network policy. Setting
# XPRA_PASSWORD enables Xpra's built-in env auth for direct connections.
TCP_OPT="${XPRA_BIND}"
if [ -n "${XPRA_PASSWORD:-}" ]; then
    TCP_OPT="${TCP_OPT},auth=env"
fi

export XPRA_DEFAULT_VFB_RESOLUTION="${XVFB_SCREEN%x*}"

log "starting Xpra on ${XPRA_BIND} (display ${XPRA_DISPLAY})"
# shellcheck disable=SC2086
exec setpriv --reuid="${DISCORD_USER}" --regid="${DISCORD_USER}" --init-groups -- \
    xpra start "${XPRA_DISPLAY}" \
        --daemon=no \
        --exit-with-children=yes \
        --start-child="/usr/bin/discord ${DISCORD_ARGS}" \
        --xvfb="Xvfb +extension Composite -screen 0 ${XVFB_SCREEN} -nolisten tcp -noreset" \
        --bind-tcp="${TCP_OPT}" \
        --html=on \
        --audio=no \
        --speaker=disabled \
        --microphone=disabled \
        --pulseaudio=no \
        --printing=no \
        --webcam=no \
        --file-transfer=no \
        --open-files=no \
        --open-url=no \
        --notifications=no \
        --system-tray=no \
        --dbus-control=no \
        --mdns=no \
        --session-name=discord \
        ${XPRA_EXTRA_ARGS:-}
