#!/bin/sh
# Copyright (C) 2026 tak-21
# SPDX-License-Identifier: GPL-3.0-only
# Installiert die Nemo-Aktion für den aktuellen Benutzer (ohne root).
#   ./install.sh              installieren oder aktualisieren
#   ./install.sh --entfernen  wieder entfernen
set -eu

quelle=$(cd "$(dirname "$0")" && pwd)
aktionen="$HOME/.local/share/nemo/actions"

if [ "${1:-}" = "--entfernen" ]; then
    rm -f "$aktionen/convert-hevc-vaapi.sh" "$aktionen/convert-hevc-vaapi.nemo_action"
    echo "convert-hevc-vaapi wurde entfernt."
    exit 0
fi

for befehl in ffmpeg ffprobe; do
    command -v "$befehl" >/dev/null || {
        echo "$befehl fehlt. Bitte installieren: sudo apt install ffmpeg" >&2
        exit 1
    }
done

mkdir -p "$aktionen"
install -m 755 "$quelle/convert-hevc-vaapi.sh" "$aktionen/"
install -m 644 "$quelle/nemo/convert-hevc-vaapi.nemo_action" "$aktionen/"
echo "Installiert in: $aktionen"
echo "Im Nemo-Kontextmenü steht jetzt „In HEVC umwandeln (VAAPI)“."
