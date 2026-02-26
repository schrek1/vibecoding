#!/usr/bin/env bash
set -euo pipefail

# Configuration
MJPEG_URL="http://01089001.pfw.ji.cz:16170/channel2"
USER="akji"
PASS="akji"
TIMEOUT=5
INTERVAL=15

# Argument parsing
LOOP_MODE=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        -tl|--timeLapse)
            LOOP_MODE=true
            if [[ -n "${2:-}" && "$2" =~ ^[0-9]+$ ]]; then
                INTERVAL="$2"
                shift 2
            else
                echo "Error: $1 requires a numeric argument." >&2
                exit 1
            fi
            ;;
        *)
            # For backward compatibility, any other param enables loop with default interval
            LOOP_MODE=true
            shift
            ;;
    esac
done

if [[ "$LOOP_MODE" == true ]]; then
    echo "Time-lapse mode enabled (Interval: ${INTERVAL}s). Press Ctrl+C to stop."
fi

# Directory setup
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURES_DIR="$SCRIPT_DIR/captures"
mkdir -p "$CAPTURES_DIR"

capture_frame() {
    # Timestamp for filename (Local time)
    local TIMESTAMP=$(date +%Y-%m-%d_%H-%M-%S)
    local OUTPUT_FILE="$CAPTURES_DIR/webcam_${TIMESTAMP}.jpg"
    local TMP_MJPEG="$CAPTURES_DIR/stream.mjpg"

    echo "Accessing MJPEG stream..." >&2
    
    # Capture a bit of the stream (at least several frames)
    # Using --http0.9 because the server response headers are minimal
    # Redirecting stderr to /dev/null to hide the expected timeout message
    if LC_ALL=C curl --http0.9 -fsSL --connect-timeout "$TIMEOUT" --max-time 5 -u "$USER:$PASS" "$MJPEG_URL" -o "$TMP_MJPEG" 2>/dev/null || [[ -s "$TMP_MJPEG" ]]; then
        # Extract a full JPEG frame from the MJPEG stream.
        # Streams often start with a partial frame, and end with a truncated one.
        # We find all SOIs (ff d8 ff) and pick a frame from the middle of the buffer.
        
        # Use LC_ALL=C for all binary grep operations to ensure byte-accurate offsets
        local SOIS=$(LC_ALL=C grep -a -b -o $'\xff\xd8\xff' "$TMP_MJPEG" | cut -d: -f1)
        local EOIS=$(LC_ALL=C grep -a -b -o $'\xff\xd9' "$TMP_MJPEG" | cut -d: -f1)
        
        local NUM_SOIS=$(echo "$SOIS" | grep -c . || echo 0)
        
        # Pick the middle frame if multiple exist, otherwise the first one.
        # Middle frames are safest because they are less likely to be truncated by curl's --max-time.
        local TARGET_INDEX=$((NUM_SOIS / 2))
        [[ "$TARGET_INDEX" -lt 1 ]] && TARGET_INDEX=1
        
        local START=$(echo "$SOIS" | sed -n "${TARGET_INDEX}p")
        
        if [[ -n "$START" ]]; then
            # Find the first EOI that comes AFTER this START
            local END=""
            for eoi in $EOIS; do
                if [[ "$eoi" -gt "$START" ]]; then
                    END="$eoi"
                    break
                fi
            done
            
            if [[ -n "$END" ]]; then
                # EOI marker is 2 bytes (ff d9). Length includes START to END+1.
                local LENGTH=$((END - START + 2))
                dd if="$TMP_MJPEG" bs=1 skip="$START" count="$LENGTH" of="$OUTPUT_FILE" 2>/dev/null
                
                # Verify that the extracted file actually ends with ff d9
                if [[ -s "$OUTPUT_FILE" ]] && [[ "$(tail -c 2 "$OUTPUT_FILE" | LC_ALL=C od -t x1 | head -n 1 | cut -d' ' -f2-)" =~ "ff d9" ]]; then
                    echo "Extracted full frame from MJPEG stream." >&2
                else
                    # If it's not a full frame, try the FIRST SOI instead as a fallback
                    local FALLBACK_START=$(echo "$SOIS" | sed -n '1p')
                    if [[ -n "$FALLBACK_START" && "$FALLBACK_START" != "$START" ]]; then
                        local FALLBACK_END=""
                        for eoi in $EOIS; do
                            if [[ "$eoi" -gt "$FALLBACK_START" ]]; then
                                FALLBACK_END="$eoi"
                                break
                            fi
                        done
                        if [[ -n "$FALLBACK_END" ]]; then
                            local FALLBACK_LENGTH=$((FALLBACK_END - FALLBACK_START + 2))
                            dd if="$TMP_MJPEG" bs=1 skip="$FALLBACK_START" count="$FALLBACK_LENGTH" of="$OUTPUT_FILE" 2>/dev/null
                            if [[ -s "$OUTPUT_FILE" ]] && [[ "$(tail -c 2 "$OUTPUT_FILE" | LC_ALL=C od -t x1 | head -n 1 | cut -d' ' -f2-)" =~ "ff d9" ]]; then
                                echo "Extracted full frame (fallback) from MJPEG stream." >&2
                            else
                                echo "Error: Fallback frame also failed validation." >&2
                                rm -f "$OUTPUT_FILE"
                            fi
                        fi
                    else
                        echo "Error: Extracted frame failed validation (no ff d9 at end)." >&2
                        rm -f "$OUTPUT_FILE"
                    fi
                fi
            else
                echo "Error: Could not find matching EOI for frame starting at offset $START." >&2
            fi
        else
            echo "Error: No JPEG SOI found in MJPEG stream buffer." >&2
        fi
    else
        echo "Error: Failed to access MJPEG stream at $MJPEG_URL." >&2
    fi
    
    # Cleanup temporary buffer
    rm -f "$TMP_MJPEG"

    # Final check that the file is not empty
    if [[ ! -s "$OUTPUT_FILE" ]]; then
        echo "Error: Could not capture a valid image." >&2
        rm -f "$OUTPUT_FILE"
        return 1
    fi

    echo "Saved: $OUTPUT_FILE"
}

if [[ "$LOOP_MODE" == true ]]; then
    while true; do
        if capture_frame; then
            echo "$(date '+%Y-%m-%d %H:%M:%S') - Capture successful."
        else
            echo "$(date '+%Y-%m-%d %H:%M:%S') - Capture failed." >&2
        fi
        echo "Waiting ${INTERVAL}s before next capture..."
        sleep "$INTERVAL"
    done
else
    if capture_frame; then
        echo "$(date '+%Y-%m-%d %H:%M:%S') - Single capture successful."
    else
        echo "$(date '+%Y-%m-%d %H:%M:%S') - Single capture failed." >&2
        exit 1
    fi
fi
