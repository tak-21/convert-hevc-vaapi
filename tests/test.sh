#!/usr/bin/env bash
# Copyright (C) 2026 tak-21
# SPDX-License-Identifier: GPL-3.0-only
# Tests mit künstlich erzeugten Videos. Benötigt eine Grafikkarte mit HEVC-VAAPI.
set -u
skript="$(cd "$(dirname "$0")/.." && pwd)/convert-hevc-vaapi.sh"
ordner=$(mktemp -d) || exit 1
trap 'rm -rf -- "$ordner"' EXIT
cd "$ordner" || exit 1
fehler=0

pruefe() {   # $1 = Beschreibung, Rest = Befehl
    local text="$1"; shift
    if "$@"; then echo "ok      $text"; else echo "FEHLER  $text"; fehler=1; fi
}
codec() { ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height -of csv=p=0 "$1"; }
ist_hevc() { [[ "$(codec "$1")" == hevc,1920,1080* ]]; }
fehlt() { [[ ! -e "$1" ]]; }

ffmpeg -v error -f lavfi -i testsrc=size=1920x1080:rate=25:duration=4 \
    -f lavfi -i sine=duration=4 -c:v libx264 -pix_fmt yuv420p -c:a aac basis.mp4 || exit 1

cp basis.mp4 a.mp4
"$skript" a.mp4 >/dev/null; pruefe "Umwandlung meldet Erfolg" test $? -eq 0
pruefe "Ergebnis ist HEVC in 1920x1080" ist_hevc a.mkv
pruefe "Original bleibt erhalten" cmp -s basis.mp4 "a [org].mp4"

name="100%d & Töne.x.mp4"
cp basis.mp4 "$name"
"$skript" --delete "$name" >/dev/null
pruefe "Sonderzeichen im Namen" ist_hevc "100%d & Töne.x.mkv"
pruefe "--delete entfernt das Original" fehlt "100%d & Töne.x [org].mp4"

cp a.mkv hevc.mkv
"$skript" --delete hevc.mkv >/dev/null
pruefe "HEVC bleibt unverändert" cmp -s a.mkv hevc.mkv

cp basis.mp4 b.mp4; echo x > b.mkv
"$skript" --delete b.mp4 >/dev/null 2>&1; pruefe "vorhandenes Ziel wird abgelehnt" test $? -eq 5
pruefe "Original dabei unverändert" cmp -s basis.mp4 b.mp4

# ffmpeg, das nach begonnener Ausgabe scheitert bzw. hängt
echte=$(command -v ffmpeg); mkdir falsch
cat > falsch/ffmpeg <<EOS
#!/bin/sh
case "\$*" in *bsf=hevc_metadata) exec "$echte" "\$@";; esac
for ziel; do :; done
echo teil > "\$ziel"
[ -z "\${HAENGEN:-}" ] || exec sleep 2
exit 1
EOS
chmod +x falsch/ffmpeg
cp basis.mp4 c.mp4
PATH="$ordner/falsch:$PATH" "$skript" --delete c.mp4 >/dev/null 2>&1
pruefe "Fehler stellt das Original wieder her" cmp -s basis.mp4 c.mp4
pruefe "Fehler hinterlässt keine Teildatei" fehlt c.mkv

HAENGEN=1 PATH="$ordner/falsch:$PATH" "$skript" --delete c.mp4 >/dev/null 2>&1 &
sleep 1; kill -TERM $!; wait $!
pruefe "Abbruch stellt das Original wieder her" cmp -s basis.mp4 c.mp4
pruefe "Abbruch hinterlässt keine Teildatei" fehlt c.mkv

exit $fehler
