#!/usr/bin/env bash
# Copyright (C) 2026 tak-21
# SPDX-License-Identifier: GPL-3.0-only

# Convert one selected video to HEVC/H.265 using VAAPI.
#
# Usage:
#
#   convert-hevc-vaapi.sh [--delete] [--notify] VIDEOFILE
#
# Conversion procedure:
#
#   1. Check whether the video is already HEVC/H.265.
#      If yes, exit without modifying the file.
#   2. Rename the original file to "filename [org].extension".
#   3. Convert it to filename.mkv.
#   4. Display a terminal progress bar.
#   5. After successful conversion:
#        --delete specified:
#            Delete the renamed original.
#
#        --delete not specified:
#            Keep the renamed original as "filename [org].extension".
#
#   6. If conversion fails or is interrupted, restore the original filename.

set -u
set -o pipefail

readonly VAAPI_DEVICE="/dev/dri/renderD128"
readonly QUALITY="24"
readonly BAR_WIDTH="50"

file=""
tmpfile=""
output=""
original_is_renamed=false
delete_original=false
notifications_enabled=false

restore_original_file() {
    if [[ "$original_is_renamed" != true ]]; then
        return 0
    fi

    # Delete an incomplete output file.
    if [[ -n "$output" && -e "$output" ]]; then
        rm -f -- "$output"
    fi

    # Restore the original filename.
    if [[ -n "$tmpfile" && -e "$tmpfile" ]]; then
        if mv -f -- "$tmpfile" "$file"; then
            original_is_renamed=false

            printf '\nOriginal file restored.\n' "$file" >&2

            return 0
        fi
    fi

    printf '\nCRITICAL ERROR: The original file could not be restored.\n' >&2
    printf 'Renamed original: %s\n' "$tmpfile" >&2

    show_notification \
        critical \
        "The original file could not be restored." \
        "Renamed original: $tmpfile"

    return 1
}


show_notification() {
    local urgency="$1"
    local title="$2"
    local message="$3"

    # Notifications are opt-in via --notify.
    if [[ "$notifications_enabled" != true ]]; then
        return 0
    fi

    if ! command -v notify-send >/dev/null 2>&1; then
        printf '\nWarning: --notify was specified, but notify-send is not available.\n' >&2
        return 0
    fi

    notify-send \
        --urgency="$urgency" \
        --icon="video-x-generic" \
        "$title" \
        "$message"
}


fail() {
    local exit_code="$1"
    shift

    local message="$*"

    restore_original_file || true

    printf '\nError: %s\n' "$message" >&2

    show_notification \
        critical \
        "HEVC conversion failed" \
        "$message"

    exit "$exit_code"
}


cleanup_on_exit() {
    local exit_code=$?

    trap - EXIT

    restore_original_file || true
    exit "$exit_code"
}


# Print one property of the first video stream. Some containers, such as
# MPEG-TS, list a stream twice, so only the first value is used.
probe_video() {
    ffprobe \
        -v error \
        -select_streams V:0 \
        -show_entries "stream=$1" \
        -of default=noprint_wrappers=1:nokey=1 \
        "$2" |
        awk 'NF && !found { print; found = 1 }'
}


show_progress_bar() {
    local duration_us="$1"

    local key=""
    local value=""
    local current_us=0
    local percent=0
    local speed=""
    local filled=0
    local empty=0
    local bar=""
    local empty_bar=""

    while IFS='=' read -r key value; do
        case "$key" in
            out_time_us)
                if [[ "$value" =~ ^[0-9]+$ ]]; then
                    current_us="$value"
                fi
                ;;

            # Some FFmpeg versions call this out_time_ms although
            # the value is expressed in microseconds.
            out_time_ms)
                if [[ "$value" =~ ^[0-9]+$ ]]; then
                    current_us="$value"
                fi
                ;;

            speed)
                speed="$value"
                ;;

            progress)
                if [[ "$value" == "end" ]]; then
                    percent=100
                elif (( duration_us > 0 )); then
                    percent=$((current_us * 100 / duration_us))

                    if (( percent > 100 )); then
                        percent=100
                    elif (( percent < 0 )); then
                        percent=0
                    fi
                fi

                filled=$((percent * BAR_WIDTH / 100))
                empty=$((BAR_WIDTH - filled))

                printf -v bar '%*s' "$filled" ''
                bar=${bar// /#}

                printf -v empty_bar '%*s' "$empty" ''
                empty_bar=${empty_bar// /-}

                if [[ -n "$speed" && "$speed" != "N/A" ]]; then
                    printf '\r[%s%s] %3d%%  speed: %s\033[K' \
                        "$bar" \
                        "$empty_bar" \
                        "$percent" \
                        "$speed"
                else
                    printf '\r[%s%s] %3d%%\033[K' \
                        "$bar" \
                        "$empty_bar" \
                        "$percent"
                fi

                if [[ "$value" == "end" ]]; then
                    printf '\n'
                fi
                ;;
        esac
    done
}


trap cleanup_on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP


# Parse command-line arguments.
for arg in "$@"; do
    case "$arg" in
        --delete)
            delete_original=true
            ;;

        --notify)
            notifications_enabled=true
            ;;

        --*)
            fail 1 "Unknown option: $arg"
            ;;

        *)
            if [[ -n "$file" ]]; then
                fail 1 "More than one input file was supplied."
            fi

            file="$arg"
            ;;
    esac
done


if [[ -z "$file" ]]; then
    fail 1 "No input file was supplied."
fi

if [[ ! -f "$file" ]]; then
    fail 1 "The selected path does not exist or is not a regular file: $file"
fi

if [[ ! -r "$file" ]]; then
    fail 1 "The selected file is not readable: $file"
fi


### Check the required programs.
for program in ffmpeg ffprobe awk; do
    if ! command -v "$program" >/dev/null 2>&1; then
        fail 9 "Required program not found: $program"
    fi
done

# The width and height options are missing in older FFmpeg versions.
if ! ffmpeg -hide_banner -h bsf=hevc_metadata 2>/dev/null |
    awk '$1 == "-width" { found = 1 } END { exit !found }'; then
    fail 9 "This FFmpeg version is too old. FFmpeg 8 is recommended."
fi


### Check the video codec BEFORE making any changes to the file.
video_codec=$(probe_video codec_name "$file")

probe_status=$?

if (( probe_status != 0 )); then
    fail 2 "Could not determine the video codec: $file"
fi

if [[ -z "$video_codec" ]]; then
    fail 2 "No video stream found in file: $file"
fi

# FFprobe reports H.265 as "hevc".
if [[ "$video_codec" == "hevc" ]]; then
    printf '\n%s already HEVC/H.265 — nothing to do\n' "$file"

    exit 0
fi


### Check the VAAPI render device.
if [[ ! -e "$VAAPI_DEVICE" ]]; then
    fail 3 "VAAPI device not found: $VAAPI_DEVICE"
fi

if [[ ! -r "$VAAPI_DEVICE" || ! -w "$VAAPI_DEVICE" ]]; then
    fail 3 "No read/write permission for VAAPI device: $VAAPI_DEVICE"
fi


### Split the input path into directory, filename, root and suffix.

tmpfile=""
parentpath=""
fname=""
fnameroot=""
suffix=""

parentpath=$(dirname -- "$file")
fname=$(basename -- "$file")
fnameroot="${fname%.*}"

if [[ -z "$fnameroot" || "$fnameroot" == "$fname" ]]; then
    # No extension, or a hidden file such as ".video".
    fnameroot="$fname"
else
    suffix=".${fname##*.}"
fi

tmpfile="$parentpath/$fnameroot [org]$suffix"
output="$parentpath/$fnameroot.mkv"


### Never overwrite an existing temporary file.
if [[ -e "$tmpfile" ]]; then
    fail 4 "Temporary file already exists: $tmpfile"
fi

# When the selected input is already filename.mkv, the output path is the
# original path and is safe because the input will first be renamed.
# For other input extensions, do not overwrite an existing filename.mkv.
if [[ "$output" != "$parentpath/$fname" && -e "$output" ]]; then
    fail 5 "Output file already exists: $output"
fi

# Rename the original before starting conversion.
if ! mv -- "$file" "$tmpfile"; then
    fail 6 "Could not create the temporary input file: $tmpfile"
fi

original_is_renamed=true

### Obtain the input duration in seconds.
duration_seconds=$(
    ffprobe \
        -v error \
        -show_entries format=duration \
        -of default=noprint_wrappers=1:nokey=1 \
        "$tmpfile"
)

if [[ ! "$duration_seconds" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    fail 7 "Could not determine the duration of the input file."
fi


### Convert the decimal duration to integer microseconds.
duration_us=$(
    awk -v duration="$duration_seconds" '
        BEGIN {
            if (duration <= 0) {
                exit 1
            }

            printf "%.0f\n", duration * 1000000
        }
    '
)

if [[ -z "$duration_us" || ! "$duration_us" =~ ^[0-9]+$ ]]; then
    fail 7 "The input duration is invalid: $duration_seconds"
fi

SOURCE_WIDTH=$(probe_video width "$tmpfile")
SOURCE_HEIGHT=$(probe_video height "$tmpfile")
SOURCE_PIX_FMT=$(probe_video pix_fmt "$tmpfile")

# Keep 10 bits per colour channel. Sources with more than 10 bits are
# reduced to 10, the most that this encoder supports.
if [[ "$SOURCE_PIX_FMT" =~ (^|[^0-9])(p0)?(9|10|12|14|16|48|64)(le|be)$ ]]; then
    upload_format="p010"
    profile="main10"
else
    upload_format="nv12"
    profile="main"
fi

# Copy subtitles unchanged. Matroska cannot store the MP4 text format, so
# that one is converted to SRT.
subtitle_options=(-c:s copy)
subtitle_index=0
while IFS= read -r subtitle_codec; do
    if [[ "$subtitle_codec" == "mov_text" ]]; then
        subtitle_options+=("-c:s:$subtitle_index" srt)
    fi
    ((subtitle_index++))
done < <(
    ffprobe \
        -v error \
        -select_streams s \
        -show_entries stream=index,codec_name \
        -of compact=p=0:nk=1 \
        "$tmpfile" |
        awk -F'|' 'NF > 1 && !seen[$1]++ { print $2 }'
)


printf '\nConverting: %s\n' "$file"

if [[ "$delete_original" == true ]]; then
    printf '\nI: Original file will be deleted after successful conversion.\n'
else
    printf '\nI: Original file will be kept after successful conversion.\n'
fi

printf '\n'


# FFmpeg writes machine-readable progress data to stdout.
# Error messages continue to be written to stderr.
ffmpeg \
    -hide_banner \
    -loglevel error \
    -nostdin \
    -nostats \
    -stats_period 0.5 \
    -progress pipe:1 \
    -vaapi_device "$VAAPI_DEVICE" \
    -i "$tmpfile" \
    -map 0:V:0 \
    -map '0:a?' \
    -map '0:s?' \
    -map '0:t?' \
    -vf "format=$upload_format,hwupload" \
    -c:v hevc_vaapi \
    -c:a copy \
    -c:t copy \
    "${subtitle_options[@]}" \
    -rc_mode CQP \
    -global_quality "$QUALITY" \
    -profile:v "$profile" \
    -bsf:v "hevc_metadata=width=${SOURCE_WIDTH}:height=${SOURCE_HEIGHT}" \
    -y \
    "$output" |
    show_progress_bar "$duration_us"

ffmpeg_status=${PIPESTATUS[0]}

if (( ffmpeg_status != 0 )); then
    fail "$ffmpeg_status" \
        "FFmpeg exited with status $ffmpeg_status."
fi

if [[ "$delete_original" == true ]]; then
    if ! rm -- "$tmpfile"; then
        original_is_renamed=false

        printf '\nWarning: conversion succeeded, but the original could not be deleted:\n' >&2
        printf '  %s\n' "$tmpfile" >&2

        show_notification \
            normal \
            "HEVC conversion completed with a warning" \
            "The output was created, but the renamed original could not be deleted."

        exit 8
    fi

    original_is_renamed=false

    printf '\nConversion completed successfully:\n'
    printf '  %s\n' "$output"

    printf '\nOriginal deleted:\n'
    printf '  %s\n\n' "$tmpfile"

else
    original_is_renamed=false

    printf '\nConversion completed successfully:\n'
    printf '  %s\n' "$output"

    printf '\nOriginal kept as:\n'
    printf '  %s\n\n' "$tmpfile"
fi

exit 0
