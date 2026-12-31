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

# Alle Spuren, Untertitel aus MP4, Anhänge, TS, 10 Bit mit Farbangaben
spuren() { ffprobe -v error -show_entries stream=codec_name -of csv=p=0 "$1" | tr -d ',' | paste -sd' '; }
sprachen() { ffprobe -v error -select_streams "$2" -show_entries stream_tags=language -of csv=p=0 "$1" | paste -sd' '; }
gleich() { [[ "$1" == "$2" ]] || { echo "        erwartet: $2"; echo "        erhalten: $1"; return 1; }; }
printf '1\n00:00:01,000 --> 00:00:02,000\nHallo\n' > u.srt
echo Schrift > schrift.ttf
mehrere=(-i basis.mp4 -i u.srt -map 0:v -map 0:a -map 0:a -map 1 -map 1 -c copy
    -metadata:s:a:0 language=ger -metadata:s:a:1 language=eng
    -metadata:s:s:0 language=ger -metadata:s:s:1 language=eng)
ffmpeg -v error "${mehrere[@]}" -attach schrift.ttf -metadata:s:t mimetype=font/ttf spuren.mkv
ffmpeg -v error "${mehrere[@]}" -c:s mov_text mp4.mp4
ffmpeg -v error -i basis.mp4 -c copy ts.ts

cp spuren.mkv vorher.mkv
"$skript" --delete spuren.mkv >/dev/null
pruefe "MKV: alle Spuren und Anhänge" gleich "$(spuren spuren.mkv)" "$(spuren vorher.mkv | sed s/h264/hevc/)"
ffmpeg -v error -y -dump_attachment:t:0 anhang.ttf -i spuren.mkv -f null -
pruefe "MKV: Inhalt des Anhangs" cmp -s schrift.ttf anhang.ttf
pruefe "MKV: Sprachen der Tonspuren" gleich "$(sprachen spuren.mkv a)" "ger eng"
"$skript" --delete mp4.mp4 >/dev/null
pruefe "MP4: alle Spuren" gleich "$(spuren mp4.mkv)" "hevc aac aac subrip subrip"
pruefe "MP4: Sprachen der Untertitel" gleich "$(sprachen mp4.mkv s)" "ger eng"
"$skript" --delete ts.ts >/dev/null
pruefe "TS wird umgewandelt" ist_hevc ts.mkv

farbe() { ffprobe -v error -select_streams v:0 -show_entries stream=profile,pix_fmt,color_space,color_transfer,color_primaries -of csv=p=0 "$1"; }
ffmpeg -v error -f lavfi -i testsrc2=size=1920x1080:rate=25:duration=2 \
    -vf "format=yuv420p10le,setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc:range=tv" \
    -c:v libvpx-vp9 -deadline realtime -cpu-used 8 hdr.mkv
"$skript" --delete hdr.mkv >/dev/null
pruefe "10 Bit und HDR-Farbangaben" gleich "$(farbe hdr.mkv)" "Main 10,yuv420p10le,bt2020nc,smpte2084,bt2020"
pruefe "8 Bit bleibt 8 Bit" gleich "$(farbe a.mkv | cut -d, -f1,2)" "Main,yuv420p"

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
