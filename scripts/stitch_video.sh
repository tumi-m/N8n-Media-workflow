#!/usr/bin/env bash
# stitch_video.sh — Concatenate video clips, overlay voiceover, add title lower-third
# Usage: ./stitch_video.sh /tmp/youtube-automation "Video Title Here"
#
# Expects:
#   WORK_DIR/clip_0.mp4 through clip_N.mp4  (stock footage clips)
#   WORK_DIR/voiceover.mp3                   (narration audio)
# Produces:
#   WORK_DIR/final_video.mp4                 (1920x1080, H.264+AAC)

set -euo pipefail

WORK_DIR="${1:?Usage: stitch_video.sh /path/to/workdir \"Video Title\"}"
VIDEO_TITLE="${2:-}"
FONT_FILE="${3:-$(dirname "$0")/../assets/font/Inter-Bold.ttf}"
OUTPUT_FILE="$WORK_DIR/final_video.mp4"
VOICEOVER="$WORK_DIR/voiceover.mp3"

# ── Validate prerequisites ────────────────────────────────────

if ! command -v ffmpeg &> /dev/null; then
    echo "ERROR: ffmpeg not found. Install with: brew install ffmpeg" >&2
    exit 1
fi

if [ ! -f "$VOICEOVER" ]; then
    echo "ERROR: Voiceover not found at $VOICEOVER" >&2
    exit 1
fi

# ── Discover clips ────────────────────────────────────────────

CLIPS=()
for f in "$WORK_DIR"/clip_*.mp4; do
    [ -f "$f" ] && CLIPS+=("$f")
done

if [ ${#CLIPS[@]} -eq 0 ]; then
    echo "ERROR: No clip_*.mp4 files found in $WORK_DIR" >&2
    exit 1
fi

echo "Found ${#CLIPS[@]} clips: ${CLIPS[*]}"

# ── Get voiceover duration ────────────────────────────────────

VO_DURATION=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$VOICEOVER")
echo "Voiceover duration: ${VO_DURATION}s"

# ── Step 1: Normalize each clip to 1920x1080, 30fps ──────────

CONCAT_LIST="$WORK_DIR/concat_list.txt"
> "$CONCAT_LIST"

for i in "${!CLIPS[@]}"; do
    NORMALIZED="$WORK_DIR/norm_${i}.mp4"
    echo "Normalizing clip $i: ${CLIPS[$i]} -> $NORMALIZED"

    ffmpeg -y -i "${CLIPS[$i]}" \
        -vf "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:black,setsar=1,fps=30" \
        -c:v libx264 -preset fast -crf 23 \
        -an \
        -t "$VO_DURATION" \
        "$NORMALIZED" 2>/dev/null

    echo "file '$NORMALIZED'" >> "$CONCAT_LIST"
done

# ── Step 2: Concatenate normalized clips ──────────────────────

CONCAT_VIDEO="$WORK_DIR/concat_raw.mp4"
echo "Concatenating ${#CLIPS[@]} normalized clips..."

ffmpeg -y -f concat -safe 0 -i "$CONCAT_LIST" \
    -c copy \
    "$CONCAT_VIDEO" 2>/dev/null

# ── Step 3: Trim/loop concatenated video to match voiceover ──

CONCAT_DURATION=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$CONCAT_VIDEO")
TRIMMED_VIDEO="$WORK_DIR/video_trimmed.mp4"

if (( $(echo "$CONCAT_DURATION < $VO_DURATION" | bc -l) )); then
    # Loop the video to cover voiceover duration
    echo "Looping video from ${CONCAT_DURATION}s to ${VO_DURATION}s..."
    ffmpeg -y -stream_loop -1 -i "$CONCAT_VIDEO" \
        -t "$VO_DURATION" \
        -c:v libx264 -preset fast -crf 23 \
        "$TRIMMED_VIDEO" 2>/dev/null
else
    # Trim to voiceover duration
    echo "Trimming video to ${VO_DURATION}s..."
    ffmpeg -y -i "$CONCAT_VIDEO" \
        -t "$VO_DURATION" \
        -c copy \
        "$TRIMMED_VIDEO" 2>/dev/null
fi

# ── Step 4: Overlay voiceover + lower-third title ─────────────

echo "Compositing final video with voiceover and title..."

# Build drawtext filter for lower-third if title and font exist
FILTER_COMPLEX=""
if [ -n "$VIDEO_TITLE" ] && [ -f "$FONT_FILE" ]; then
    # Lower-third: semi-transparent bar with title text, visible for first 8 seconds
    FILTER_COMPLEX="drawbox=y=ih-ih/6:color=black@0.6:width=iw:height=ih/6:t=fill:enable='between(t,2,8)',drawtext=fontfile=${FONT_FILE}:text='${VIDEO_TITLE}':fontcolor=white:fontsize=42:x=(w-text_w)/2:y=h-h/6+(h/6-text_h)/2:enable='between(t,2,8)'"
elif [ -n "$VIDEO_TITLE" ]; then
    # Fallback without custom font
    FILTER_COMPLEX="drawbox=y=ih-ih/6:color=black@0.6:width=iw:height=ih/6:t=fill:enable='between(t,2,8)',drawtext=text='${VIDEO_TITLE}':fontcolor=white:fontsize=42:x=(w-text_w)/2:y=h-h/6+(h/6-text_h)/2:enable='between(t,2,8)'"
fi

if [ -n "$FILTER_COMPLEX" ]; then
    ffmpeg -y -i "$TRIMMED_VIDEO" -i "$VOICEOVER" \
        -vf "$FILTER_COMPLEX" \
        -c:v libx264 -preset fast -crf 20 \
        -c:a aac -b:a 192k \
        -map 0:v:0 -map 1:a:0 \
        -shortest \
        -movflags +faststart \
        "$OUTPUT_FILE" 2>/dev/null
else
    ffmpeg -y -i "$TRIMMED_VIDEO" -i "$VOICEOVER" \
        -c:v libx264 -preset fast -crf 20 \
        -c:a aac -b:a 192k \
        -map 0:v:0 -map 1:a:0 \
        -shortest \
        -movflags +faststart \
        "$OUTPUT_FILE" 2>/dev/null
fi

# ── Step 5: Validate output ───────────────────────────────────

if [ ! -s "$OUTPUT_FILE" ]; then
    echo "ERROR: Final video is empty or missing at $OUTPUT_FILE" >&2
    exit 1
fi

FINAL_DURATION=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUTPUT_FILE")
FINAL_SIZE=$(du -h "$OUTPUT_FILE" | cut -f1)
echo "Final video: $OUTPUT_FILE (duration: ${FINAL_DURATION}s, size: ${FINAL_SIZE})"

# ── Step 6: Clean up intermediate files ───────────────────────

rm -f "$WORK_DIR"/norm_*.mp4 "$CONCAT_LIST" "$CONCAT_VIDEO" "$TRIMMED_VIDEO"
echo "Cleaned up intermediate files."
