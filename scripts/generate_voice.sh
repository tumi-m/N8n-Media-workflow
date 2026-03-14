#!/usr/bin/env bash
# generate_voice.sh — Generate voiceover audio using edge-tts
# Usage: ./generate_voice.sh "Script text here" /tmp/youtube-automation/voiceover.mp3
# Voice: en-ZA-LelaNeural (South African English, female)

set -euo pipefail

SCRIPT_TEXT="${1:?Usage: generate_voice.sh \"text\" output.mp3}"
OUTPUT_FILE="${2:-/tmp/youtube-automation/voiceover.mp3}"

# Ensure output directory exists
mkdir -p "$(dirname "$OUTPUT_FILE")"

# Check edge-tts is installed
if ! command -v edge-tts &> /dev/null; then
    echo "ERROR: edge-tts not found. Install with: pip install edge-tts" >&2
    exit 1
fi

# Generate voiceover
echo "Generating voiceover (en-ZA-LelaNeural)..."
edge-tts \
    --text "$SCRIPT_TEXT" \
    --voice "en-ZA-LelaNeural" \
    --write-media "$OUTPUT_FILE"

# Validate output
if [ ! -s "$OUTPUT_FILE" ]; then
    echo "ERROR: edge-tts produced empty file at $OUTPUT_FILE" >&2
    exit 1
fi

DURATION=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUTPUT_FILE" 2>/dev/null || echo "unknown")
echo "Voiceover generated: $OUTPUT_FILE (duration: ${DURATION}s)"
