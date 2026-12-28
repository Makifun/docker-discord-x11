#!/usr/bin/env python3
"""Download Discord's optional Linux host modules for the image seed."""

import io
import os
import sys
import tarfile
import urllib.request

import brotli

MODULES = (
    "discord_krisp",
    "discord_rpc",
    "discord_game_utils",
    "discord_zstd",
)
MODULE_VERSION = 1
BASE_URL = "https://dl.discordapp.net/distro/app/stable/linux/x64/{version}/{module}/{module_version}/full.distro"


def main() -> int:
    version = sys.argv[1]
    dest = sys.argv[2]

    for module in MODULES:
        url = BASE_URL.format(
            version=version, module=module, module_version=MODULE_VERSION
        )
        print(f"fetching {module} from {url}", flush=True)
        request = urllib.request.Request(url, headers={"User-Agent": "Discord-Updater/1"})
        with urllib.request.urlopen(request, timeout=120) as response:
            archive = brotli.decompress(response.read())

        out_dir = os.path.join(
            dest, version, "modules", f"{module}-{MODULE_VERSION}", module
        )
        os.makedirs(out_dir, exist_ok=True)
        with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
            for member in tar.getmembers():
                if not member.isfile() or not member.name.startswith("files/"):
                    continue
                rel = member.name[len("files/") :]
                path = os.path.join(out_dir, rel)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with tar.extractfile(member) as src, open(path, "wb") as dst:
                    dst.write(src.read())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
