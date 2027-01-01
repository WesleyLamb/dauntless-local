#!/usr/bin/env bash
set -euo pipefail
export WINEPREFIX="/home/lamb/Games/dauntless-forever"
export WINEARCH="win64"
export WINEDLLOVERRIDES="dxgi=n,b"
export WINEFSYNC=1
cd "$WINEPREFIX/drive_c/Games/DauntlessForever"
exec wine "Dauntless Forever.exe" --no-sandbox "$@"
