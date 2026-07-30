#!/usr/bin/env bash

# Check for required Linux tools
command -v ffmpeg >/dev/null || { echo "Error: Install ffmpeg"; exit 1; }
command -v ffprobe >/dev/null || { echo "Error: Install ffmpeg (ffprobe missing)"; exit 1; }
command -v numfmt >/dev/null || { echo "Error: Install coreutils (numfmt missing)"; exit 1; }

# Determine the best RAM-disk path to eliminate SSD wear
if [[ -d "/dev/shm" && -w "/dev/shm" ]]; then
    RAM_DISK="/dev/shm"
else
    RAM_DISK="/tmp" # Fallback if shared memory isn't available
fi

echo "=========================================================="
echo "      VIDEO OPTIMIZER AND COMPRESSOR BY ALEKS LEVET       "
echo "=========================================================="

echo
echo "Codec (Optimized for MAX Efficiency):"
echo "  1) H.265 / HEVC (Deep software analysis, slow PICK THIS)"
echo "  2) AV1 (Absolute maximum compression, extremely slow)"
echo "  3) H.265 / HEVC (AMD VA-API Hardware - FAST but POOR compression efficiency, NOT RECOMMENDED)"
read -rp "Choice [1]: " CODEC_CHOICE
CODEC_CHOICE=${CODEC_CHOICE:-1}

USE_HW=false
X265_OPTS=()
SVTAV1_OPTS=()
PRESET=""

case "$CODEC_CHOICE" in
    1)
        VCODEC="libx265"
        echo
        echo "Select Speed:"
        echo "  1) slow (Fastest processing, only if you're in a hurry)"
        echo "  2) slower (Great middle-ground, use this pls)"
        echo "  3) veryslow (a little more space savings, brutal on CPU, NOT RECOMMENDED)"
        read -rp "Choice [2]: " PRESET_CHOICE
        PRESET_CHOICE=${PRESET_CHOICE:-2}
        case "$PRESET_CHOICE" in
            1) PRESET="slow" ;;
            2) PRESET="slower" ;;
            3) PRESET="veryslow" ;;
            *) PRESET="slower" ;;
        esac
        X265_OPTS=(-x265-params "aq-mode=3:rc-lookahead=60:me=star:subme=7")
        ;;
    2)
        VCODEC="libsvtav1"
        echo "Select AV1 Preset Speed (Lower numbers are slower but compress more):"
        echo "  1) 5 (Faster processing)"
        echo "  2) 4 (Highly recommended sweet spot)"
        echo "  3) 3 (Extremely slow, maximum compression math)"
        read -rp "Choice [2]: " PRESET_CHOICE
        PRESET_CHOICE=${PRESET_CHOICE:-2}
        case "$PRESET_CHOICE" in
            1) PRESET="5" ;;
            2) PRESET="4" ;;
            3) PRESET="3" ;;
            *) PRESET="4" ;;
        esac
        SVTAV1_OPTS=(-svtav1-params "tune=0")
        ;;
    3)
        VCODEC="hevc_vaapi"
        USE_HW=true
        ;;
    *)
        echo "Invalid choice"
        exit 1
        ;;
esac

# Configure Concurrency and Threads
CPU_CORES=$(nproc 2>/dev/null || echo 8)
echo
echo "Parallel Processing Layout:"
read -rp "How many videos to process simultaneously? [2]: " MAX_JOBS
MAX_JOBS=${MAX_JOBS:-2}

THREADS=""
if [[ "$USE_HW" = false ]]; then
    REC_THREADS=$((CPU_CORES / MAX_JOBS))
    [[ $REC_THREADS -lt 1 ]] && REC_THREADS=1

    echo
    echo "CPU Thread Configuration (System detected $CPU_CORES total threads):"
    echo "  - Recommended for $MAX_JOBS parallel jobs: $REC_THREADS threads per instance"
    read -rp "Threads per instance [$REC_THREADS]: " USER_THREADS
    THREADS=${USER_THREADS:-$REC_THREADS}
fi

echo
echo "Resolution:"
echo "  1) Keep original"
echo "  2) 1080p"
echo "  3) 720p"
echo "  4) 480p"
echo "  5) Custom width"
read -rp "Choice [1]: " RES_CHOICE
RES_CHOICE=${RES_CHOICE:-1}

case "$RES_CHOICE" in
    1) SCALE="" ;;
    2) SCALE="1920" ;;
    3) SCALE="1280" ;;
    4) SCALE="854" ;;
    5)
        read -rp "Width: " SCALE
        ;;
    *)
        exit 1
        ;;
esac

echo
echo "Framerate:"
echo "  1) Keep original"
echo "  2) 60 FPS"
echo "  3) 30 FPS"
echo "  4) 24 FPS"
echo "  5) Custom"
read -rp "Choice [1]: " FPS_CHOICE
FPS_CHOICE=${FPS_CHOICE:-1}

case "$FPS_CHOICE" in
    1) FPS="" ;;
    2) FPS="60" ;;
    3) FPS="30" ;;
    4) FPS="24" ;;
    5)
        read -rp "FPS: " FPS
        ;;
    *)
        exit 1
        ;;
esac

echo
echo "Compression:"
echo "  1) Near-lossless"
echo "  2) Balanced (Recommended)"
echo "  3) High compression"
echo "  4) Extreme compression"
read -rp "Choice [2]: " CRF_CHOICE
CRF_CHOICE=${CRF_CHOICE:-2}

case "$CRF_CHOICE" in
    1) CRF=22; HW_Q=22 ;;
    2) CRF=26; HW_Q=26 ;;
    3) CRF=30; HW_Q=31 ;;
    4) CRF=34; HW_Q=36 ;;
    *)
        exit 1
        ;;
esac

# --- TARGET QUEUE INTELLIGENT INTAKE ENGINE ---
echo
echo "=========================================="
echo "      VIDEO FILES/FOLDERS SELECTION       "
echo "=========================================="

INPUT_ITEMS=()
FILES=()

while true; do
    echo
    if [[ ${#INPUT_ITEMS[@]} -eq 0 ]]; then
        read -rp "Drag and drop your primary folder or file here (or write path manually if you're in a tty): " TARGET
    else
        read -rp "Drag another folder/file to add to queue (or press ENTER to finish): " TARGET
    fi

    # Handle pasted/typed quotes
    TARGET="${TARGET#\'}"
    TARGET="${TARGET%\'}"
    TARGET="${TARGET#\"}"
    TARGET="${TARGET%\"}"

    # --- FIX: Handle SMB network paths (KDE & GNOME Translation) ---
    if [[ "$TARGET" == smb://* ]]; then
        echo -e "\033[1;33m[Network Drive Detected]\033[0m Checking mount status..."

        # Decode standard URL-encoded spaces (%20)
        TARGET="${TARGET//%20/ }"
        temp="${TARGET#smb://}"
        uid=$(id -u)

        # --- Automated Dolphin/KDE Wake-up Call ---
        if command -v kioclient5 >/dev/null 2>&1; then
            kioclient5 ls "$TARGET" >/dev/null 2>&1 &
            sleep 1.5
        elif command -v kioclient >/dev/null 2>&1; then
            kioclient ls "$TARGET" >/dev/null 2>&1 &
            sleep 1.5
        fi

        # 1. Check KDE (Dolphin) kio-fuse path
        kio_mount=$(find "/run/user/$uid" -maxdepth 1 -type d -name "kio-fuse-*" 2>/dev/null | head -n 1)

        # 2. Extract GNOME (Nautilus) gvfs variables
        server="${temp%%/*}"
        rest="${temp#*/}"
        share="${rest%%/*}"
        filepath="${rest#*/}"
        [[ "$share" == "$rest" ]] && filepath=""

        if [[ -n "$kio_mount" && -d "$kio_mount/smb/$temp" ]]; then
            # KDE Dolphin Match
            TARGET="$kio_mount/smb/$temp"
            echo -e " -> Auto-mounted KDE kio-fuse folder: \033[1;32m$TARGET\033[0m"
        elif [[ -d "/run/user/$uid/gvfs/smb-share:server=$server,share=$share" ]]; then
            # GNOME Nautilus Match
            gvfs_base="/run/user/$uid/gvfs/smb-share:server=$server,share=$share"
            if [[ -n "$filepath" ]]; then
                TARGET="$gvfs_base/$filepath"
            else
                TARGET="$gvfs_base"
            fi
            echo -e " -> Found GNOME gvfs mount: \033[1;32m$TARGET\033[0m"
        else
            echo -e "\033[1;91m[Critical Error]\033[0m Could not locate or auto-mount the hidden network bridge."
            echo "Make sure Dolphin is running and you have access to the network share."
            exit 1
        fi
        echo
    fi

    # FIX: Structural break check evaluated first to clear empty string entries
    if [[ -z "$TARGET" ]]; then
        if [[ ${#INPUT_ITEMS[@]} -gt 0 ]]; then
            break
        else
            echo "❌ You must add at least one valid folder or file before continuing."
            continue
        fi
    fi

    if [[ -d "$TARGET" ]]; then
        INPUT_ITEMS+=("[DIR]  $(basename "$TARGET")")
        echo "✓ Successfully added folder: $(basename "$TARGET")"

        # Scan for videos inside this specific folder immediately
        while IFS= read -r -d '' FILE; do
            FILES+=("$FILE")
        done < <(find "$TARGET" -type f ! -name "._*" \( \
            -iname "*.mp4" -o \
            -iname "*.mkv" -o \
            -iname "*.mov" -o \
            -iname "*.avi" -o \
            -iname "*.webm" \
        \) -print0)

    elif [[ -f "$TARGET" ]]; then
        # Validate that the file is an eligible container extension
        EXT="${TARGET##*.}"
        EXT_LOWER=$(echo "$EXT" | tr '[:upper:]' '[:lower:]')
        if [[ "$EXT_LOWER" =~ ^(mp4|mkv|mov|avi|webm)$ ]]; then
            INPUT_ITEMS+=("[FILE] $(basename "$TARGET")")
            FILES+=("$TARGET")
            echo "✓ Successfully added file: $(basename "$TARGET")"
        else
            echo "❌ Error: File extension .$EXT is not supported. Use MP4, MKV, MOV, AVI, or WEBM."
        fi
    else
        echo "❌ Error: Path not found or invalid workspace drop. Please try again."
    fi
done

TOTAL_FILES=${#FILES[@]}

if [[ $TOTAL_FILES -eq 0 ]]; then
    echo "No matching video files found across your selections. Exiting."
    exit 0
fi

echo
echo "=========================================="
echo "              FUCKING SUMMARY              "
echo "=========================================="
echo "Targets Queued:"
for item in "${INPUT_ITEMS[@]}"; do
    echo "  -> $item"
done
echo "----------------------------------------"
echo "Total Files : $TOTAL_FILES videos staged for engine processing"
echo "Codec       : $VCODEC"
[[ "$USE_HW" = true ]] && echo "Quality     : $HW_Q (Hardware mode)" || echo "CRF         : $CRF (Software mode)"
[[ -n "$PRESET" ]] && echo "Preset      : $PRESET"
echo "Parallel    : $MAX_JOBS processing slots active"
[[ -n "$THREADS" ]] && echo "Threads/Job : $THREADS threads limited" || echo "Threads/Job : Auto"
echo "Output      : Non-stop parallel processing directly to .mp4 ."

[[ -n "$SCALE" ]] && echo "Width       : $SCALE" || echo "Width       : original"
[[ -n "$FPS" ]] && echo "FPS         : $FPS" || echo "FPS         : original"

echo
read -rp "Proceed with optimization? (recommended to leave this overnight) [y/N] " CONFIRM
[[ "$CONFIRM" =~ ^[Yy]$ ]] || exit 0

# --- State Arrays & Tracking Counters ---
declare -A SLOT_PID
declare -A SLOT_META
declare -A PID_FILE
declare -A PID_TMP
declare -A PID_LOG
declare -A PID_START
declare -A PID_OLD_SIZE

TOTAL_ORIG_SIZE=0
TOTAL_SMOL_SIZE=0
TOTAL_SAVED=0
COUNT=0
SKIPPED=0
FINAL_DELETION_QUEUE=()

# --- High Visibility Terminal Neon Colors Array ---
SLOT_COLORS=(
    "\033[1;36m" # Bright Neon Cyan
    "\033[1;32m" # Bright Neon Green
    "\033[1;33m" # Bright Neon Yellow
    "\033[1;35m" # Bright Neon Magenta
    "\033[1;94m" # Bright Light Blue
    "\033[1;91m" # Bright Light Red
)
NC="\033[0m"      # Reset Color
DIM="\033[1;30m"   # Idle State Grey

format_time() {
    local T=$1
    local H=$((T / 3600))
    local M=$(( (T % 3600) / 60 ))
    local S=$((T % 60))
    printf "%02d:%02d:%02d" "$H" "$M" "$S"
}

# Master Emergency Intercept
abort_cleanup() {
    trap '' SIGINT SIGTERM
    printf "\033[?25h"
    echo -e "\n\n!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
    echo "OH NO: USER ABORT DETECTED! Force-killing all active background tasks..."
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"

    pkill -9 -P $$ 2>/dev/null

    for slot in "${!SLOT_PID[@]}"; do
        pid="${SLOT_PID[$slot]}"
        if [[ -n "$pid" ]]; then
            rm -f "${PID_TMP[$pid]}" 2>/dev/null
            rm -f "${PID_LOG[$pid]}" 2>/dev/null
        fi
    done
    echo "Shutdown complete. All systems clear. (why did you kill me?)"
    exit 1
}
trap abort_cleanup SIGINT SIGTERM

normal_exit_cleanup() {
    printf "\033[?25h"
    for pid in "${!PID_LOG[@]}"; do
        rm -f "${PID_LOG[$pid]}" 2>/dev/null
    done
}
trap normal_exit_cleanup EXIT

SCRIPT_START_TIME=$(date +%s)

echo
printf "\033[?25l" # Hide terminal cursor for crisp UI drawing

# --- Main Engine Processing Pipeline Wrap ---
while true; do
    FILE_INDEX=0
    COMPLETED_COUNT=0
    LINES_PRINTED=0
    PAUSED=false
    TOTAL_FILES=${#FILES[@]}

    if [[ $TOTAL_FILES -eq 0 ]]; then
        break
    fi

    # Batch tracking queue for the current iteration
    DELETION_QUEUE=()

    while [[ $COMPLETED_COUNT -lt $TOTAL_FILES ]]; do

        # 1. Pipeline Loader: Distribute entries to vacant hardware runner slots
        if [[ "$PAUSED" == false ]]; then
            for ((slot=1; slot<=MAX_JOBS; slot++)); do
                if [[ -z "${SLOT_PID[$slot]}" && $FILE_INDEX -lt $TOTAL_FILES ]]; then
                    FILE="${FILES[$FILE_INDEX]}"
                    ((FILE_INDEX++))

                    BASE=$(basename "$FILE")
                    DIR=$(dirname "$FILE")
                    NAME="${BASE%.*}"

                    if [[ "$NAME" == *_smol ]]; then
                        printf "\r\033[K[SKIP] Already marked as optimized: %s\n" "$BASE"
                        ((SKIPPED++))
                        ((COMPLETED_COUNT++))
                        ((slot--))
                        continue
                    fi

                    TMP="$DIR/${NAME}_smol.mp4"

                    if [[ -f "$TMP" ]]; then
                        printf "\r\033[K[PRESERVED] Found existing _smol for: %s\n" "$BASE"
                        DELETION_QUEUE+=("$FILE")
                        ((COMPLETED_COUNT++))
                        ((slot--))
                        continue
                    fi

                    if [[ ! -r "$FILE" || ! -w "$DIR" ]]; then
                        printf "\r\033[K[ERROR] File unreadable or folder unwritable: %s\n" "$BASE"
                        ((COMPLETED_COUNT++))
                        ((slot--))
                        continue
                    fi

                    OLD_SIZE=$(stat -c%s "$FILE" 2>/dev/null || echo 0)

                    VID_CODEC=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 "$FILE" 2>/dev/null | tr -d $'\r\n,' || echo "N/A")
                    VID_WIDTH=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of default=noprint_wrappers=1:nokey=1 "$FILE" 2>/dev/null | tr -d $'\r\n,' || echo "N/A")
                    VID_HEIGHT=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of default=noprint_wrappers=1:nokey=1 "$FILE" 2>/dev/null | tr -d $'\r\n,' || echo "N/A")
                    RAW_FPS=$(ffprobe -v error -select_streams v:0 -show_entries stream=avg_frame_rate -of default=noprint_wrappers=1:nokey=1 "$FILE" 2>/dev/null | tr -d $'\r\n,' || echo "N/A")
                    RAW_DUR=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$FILE" 2>/dev/null | tr -d $'\r\n,')

                    VID_FPS="N/A"
                    if [[ -n "$RAW_FPS" && "$RAW_FPS" != "N/A" ]]; then
                        if [[ "$RAW_FPS" == *"/"* ]]; then
                            VID_FPS=$(awk "BEGIN {if ($RAW_FPS > 0) printf \"%.2f\", ($RAW_FPS); else print \"0\"}")
                        else
                            VID_FPS="$RAW_FPS"
                        fi
                    fi

                    DUR_FMT="N/A"
                    if [[ -n "$RAW_DUR" && "$RAW_DUR" != "N/A" ]]; then
                        DUR_FMT=$(awk -v d="$RAW_DUR" 'BEGIN { h=int(d/3600); m=int((d%3600)/60); s=int(d%60); printf "%02d:%02d:%02d\n", h, m, s }')
                    fi

                    SLOT_META[$slot]="$BASE (${VID_WIDTH}x${VID_HEIGHT} | ${VID_FPS} fps | Codec: ${VID_CODEC} | Duration: ${DUR_FMT} | Size: $(numfmt --to=iec-i --suffix=B "$OLD_SIZE"))"

                    FILTERS=()
                    if [[ -n "$SCALE" ]]; then
                        FILTERS+=("scale='min(${SCALE},iw)':-2")
                    fi
                    if [[ -n "$FPS" ]]; then
                        FILTERS+=("fps=${FPS}")
                    fi
                    if [[ "$USE_HW" = true ]]; then
                        FILTERS+=("format=nv12" "hwupload")
                    fi

                    VF=""
                    if [[ ${#FILTERS[@]} -gt 0 ]]; then
                        VF=$(IFS=, ; echo "${FILTERS[*]}")
                    fi

                    CMD=(ffmpeg -nostdin -hide_banner -loglevel error -stats -fflags +genpts)
                    [[ -n "$THREADS" ]] && CMD+=(-threads "$THREADS")
                    [[ "$USE_HW" = true ]] && CMD+=(-vaapi_device /dev/dri/renderD128)
                    CMD+=(-i "$FILE")
                    [[ -n "$VF" ]] && CMD+=(-vf "$VF")
                    CMD+=(-c:v "$VCODEC")

                    if [[ "$USE_HW" = true ]]; then
                        CMD+=(-global_quality "$HW_Q")
                    else
                        CMD+=(-preset "$PRESET" -crf "$CRF")
                        [[ "$VCODEC" == "libx265" ]] && CMD+=("${X265_OPTS[@]}")
                        [[ "$VCODEC" == "libsvtav1" ]] && CMD+=("${SVTAV1_OPTS[@]}")
                    fi

                    CMD+=(
                        -c:a aac
                        -b:a 128k
                        -map_metadata 0
                        -movflags +faststart
                        -max_muxing_queue_size 4096
                        -y
                        "$TMP"
                    )

                    TMP_LOG=$(mktemp "$RAM_DISK/ffmpeg_job_XXXXXX.log")

                    "${CMD[@]}" >/dev/null 2>"$TMP_LOG" &
                    NEW_PID=$!

                    SLOT_PID[$slot]=$NEW_PID
                    PID_FILE[$NEW_PID]="$FILE"
                    PID_TMP[$NEW_PID]="$TMP"
                    PID_LOG[$NEW_PID]="$TMP_LOG"
                    PID_START[$NEW_PID]=$(date +%s)
                    PID_OLD_SIZE[$NEW_PID]=$OLD_SIZE
                fi
            done
        fi

        # 2. Terminal UI Dashboard Render
        LINES_PRINTED=0
        if [[ "$PAUSED" == true ]]; then
            printf "\r\033[K\033[1;93m--- Processing videos [PAUSED - Press 'r' to Resume] ---\033[0m\n"
        else
            printf "\r\033[K--- Processing videos [Press 'p' to Pause] ---\n"
        fi
        ((LINES_PRINTED++))

        for ((slot=1; slot<=MAX_JOBS; slot++)); do
            COLOR_IDX=$(( (slot - 1) % ${#SLOT_COLORS[@]} ))
            COLOR="${SLOT_COLORS[$COLOR_IDX]}"
            pid="${SLOT_PID[$slot]}"

            if [[ -n "$pid" ]]; then
                raw_line=""
                if [[ -f "${PID_LOG[$pid]}" ]]; then
                    raw_line=$(tr '\r' '\n' < "${PID_LOG[$pid]}" 2>/dev/null | tail -n 1)
                    if [[ "$raw_line" =~ (frame=.*time=[0-9:.]+) ]]; then
                        raw_line="${BASH_REMATCH[1]}"
                    fi
                fi

                if [[ "$PAUSED" == true ]]; then
                    printf "\r\033[K  ${COLOR}[Slot %d]${NC} %s\n" "$slot" "${SLOT_META[$slot]}"
                    ((LINES_PRINTED++))
                    printf "\r\033[K            ${COLOR}↳${NC} \033[1;33m[Zzz... Paused]\033[0m %s\n" "${raw_line:-Configuring process...}"
                    ((LINES_PRINTED++))
                else
                    printf "\r\033[K  ${COLOR}[Slot %d]${NC} %s\n" "$slot" "${SLOT_META[$slot]}"
                    ((LINES_PRINTED++))
                    printf "\r\033[K            ${COLOR}↳${NC} %s\n" "${raw_line:-Configuring process...}"
                    ((LINES_PRINTED++))
                fi
            else
                printf "\r\033[K  ${DIM}[Slot %d] [Idle - Queue Empty]${NC}\n" "$slot"
                ((LINES_PRINTED++))
                printf "\r\033[K            ${DIM}↳ -${NC}\n"
                ((LINES_PRINTED++))
            fi

            printf "\r\033[K\n"
            ((LINES_PRINTED++))
        done
        printf "\r\033[K----------------------------------------\n"
        ((LINES_PRINTED++))

        # Explicit Key Binding Intercept: Listen for 'p' and 'r'
        IFS= read -t 1 -n 1 -s KEY
        if [[ "$KEY" == "p" || "$KEY" == "P" ]]; then
            if [[ "$PAUSED" == false ]]; then
                PAUSED=true
                printf "\r\033[K\033[1;33m[PAUSE INITIATED] Sending SIGSTOP to all encoding engines...\033[0m\n"
                ((LINES_PRINTED++))
                for slot in "${!SLOT_PID[@]}"; do
                    kill -STOP "${SLOT_PID[$slot]}" 2>/dev/null
                done
            fi
        elif [[ "$KEY" == "r" || "$KEY" == "R" ]]; then
            if [[ "$PAUSED" == true ]]; then
                PAUSED=false
                for slot in "${!SLOT_PID[@]}"; do
                    kill -CONT "${SLOT_PID[$slot]}" 2>/dev/null
                done
            fi
        fi

        # 3. Dynamic Reap Process
        for ((slot=1; slot<=MAX_JOBS; slot++)); do
            pid="${SLOT_PID[$slot]}"
            if [[ -n "$pid" ]]; then
                if ! kill -0 "$pid" 2>/dev/null; then
                    wait "$pid"
                    exit_status=$?

                    file="${PID_FILE[$pid]}"
                    tmp_out="${PID_TMP[$pid]}"
                    log_file="${PID_LOG[$pid]}"
                    old_size="${PID_OLD_SIZE[$pid]}"
                    bname=$(basename "$file")

                    file_end_time=$(date +%s)
                    file_elapsed=$((file_end_time - PID_START[$pid]))

                    printf "\033[%dA\033[J" "$LINES_PRINTED" 2>/dev/null
                    LINES_PRINTED=0

                    CURRENT_DONE=$((COMPLETED_COUNT + 1))
                    FILES_LEFT=$((TOTAL_FILES - CURRENT_DONE))
                    PROG_PCT=$(awk "BEGIN {printf \"%.1f\", ($CURRENT_DONE/$TOTAL_FILES)*100}")

                    if [[ $exit_status -eq 0 ]]; then
                        NEW_SIZE=$(stat -c%s "$tmp_out" 2>/dev/null || echo 0)
                        if [[ "$NEW_SIZE" -ge "$old_size" ]]; then
                            printf "Notice: Optimized file is larger than original for %s. Preserving original.\n" "$bname"
                            rm -f "$tmp_out"
                            ((SKIPPED++))
                        else
                            touch -r "$file" "$tmp_out" 2>/dev/null
                            PERCENT=$(awk "BEGIN {printf \"%.1f\", (($old_size - $NEW_SIZE)/$old_size)*100}")

                            ABS_SRC=$(readlink -f "$file" 2>/dev/null || echo "$file")
                            ABS_DST=$(readlink -f "$tmp_out" 2>/dev/null || echo "$tmp_out")

                            printf "[SUCCESS] Finished Processing File: %s\n" "$bname"
                            printf "          Source Path     : %s\n" "$ABS_SRC"
                            printf "          Optimized Path  : %s\n" "$ABS_DST"
                            printf "          Duration of Run : %s\n" "$(format_time "$file_elapsed")"
                            printf "          Initial Size    : %s\n" "$(numfmt --to=iec-i --suffix=B "$old_size")"
                            printf "          Final Size      : %s\n" "$(numfmt --to=iec-i --suffix=B "$NEW_SIZE")"
                            printf "          Size Reduction  : %s%%\n" "$PERCENT"
                            printf "          Progress        : %d/%d done, %d left (%s%%)\n" "$CURRENT_DONE" "$TOTAL_FILES" "$FILES_LEFT" "$PROG_PCT"
                            DELETION_QUEUE+=("$file")
                        fi
                    else
                        printf "[CRITICAL ERROR] FFmpeg structural breakdown crashed processing: %s\n" "$bname"
                        rm -f "$tmp_out"
                    fi

                    rm -f "$log_file"
                    unset "SLOT_PID[$slot]"
                    unset "SLOT_META[$slot]"
                    unset "PID_FILE[$pid]"
                    unset "PID_TMP[$pid]"
                    unset "PID_LOG[$pid]"
                    unset "PID_START[$pid]"
                    unset "PID_OLD_SIZE[$pid]"

                    ((COMPLETED_COUNT++))
                fi
            fi
        done

        if [[ $LINES_PRINTED -gt 0 && $COMPLETED_COUNT -lt $TOTAL_FILES ]]; then
            printf "\033[%dA" "$LINES_PRINTED"
        fi
    done

    # --- FAST INTEGRITY VERIFICATION ENGINE ---
    echo
    echo "=========================================="
    echo "      INTEGRITY VERIFICATION PHASE        "
    echo "=========================================="
    echo "Performing fast structural analysis on completed batch files..."

    RETRY_FILES=()

    for file in "${DELETION_QUEUE[@]}"; do
        DIR=$(dirname "$file")
        BASE=$(basename "$file")
        NAME="${BASE%.*}"
        TMP="$DIR/${NAME}_smol.mp4"

        # Check container and stream health swiftly using ffprobe
        if ffprobe -v error -show_format -show_streams "$TMP" >/dev/null 2>&1; then
            FINAL_DELETION_QUEUE+=("$file")
        else
            echo -e "\033[1;31m❌ Verification Failed:\033[0m ${NAME}_smol.mp4 is corrupt or incomplete."
            echo "   Removing broken file..."

            # --- FIX: Safe Lock Breakout Handling ---
            rm -f "$TMP" 2>/dev/null
            if [[ -f "$TMP" ]]; then
                echo -e "   \033[1;31m[CRITICAL PERMISSION ERROR]\033[0m Could not delete the broken file on your SMB share."
                echo "   Skipping this file to prevent an infinite loop. Check your network write permissions!"
            else
                echo "   Queuing original for re-processing..."
                RETRY_FILES+=("$file")
            fi
        fi
    done

    if [[ ${#RETRY_FILES[@]} -eq 0 ]]; then
        echo "✓ Current batch passed integrity checks successfully!"
        break
    else
        echo "🔄 ${#RETRY_FILES[@]} file(s) failed. Recycling back into processing pipeline..."
        FILES=("${RETRY_FILES[@]}")
        echo "------------------------------------------"
        sleep 2
    fi
done

printf "\033[?25h"
SCRIPT_END_TIME=$(date +%s)
TOTAL_ELAPSED=$((SCRIPT_END_TIME - SCRIPT_START_TIME))

# Re-assign verified items back to the master deletion list
DELETION_QUEUE=("${FINAL_DELETION_QUEUE[@]}")

# Recalculate strictly accurate totals based only on successfully verified files
TOTAL_ORIG_SIZE=0
TOTAL_SMOL_SIZE=0
TOTAL_SAVED=0
COUNT=0

for f in "${DELETION_QUEUE[@]}"; do
    DIR=$(dirname "$f")
    BASE=$(basename "$f")
    NAME="${BASE%.*}"
    TMP="$DIR/${NAME}_smol.mp4"

    OLD_SIZE=$(stat -c%s "$f" 2>/dev/null || echo 0)
    NEW_SIZE=$(stat -c%s "$TMP" 2>/dev/null || echo 0)

    if [[ "$OLD_SIZE" -gt 0 && "$NEW_SIZE" -gt 0 ]]; then
        SAVED=$((OLD_SIZE - NEW_SIZE))
        TOTAL_ORIG_SIZE=$((TOTAL_ORIG_SIZE + OLD_SIZE))
        TOTAL_SMOL_SIZE=$((TOTAL_SMOL_SIZE + NEW_SIZE))
        TOTAL_SAVED=$((TOTAL_SAVED + SAVED))
        ((COUNT++))
    fi
done

if [[ $COUNT -gt 0 ]]; then
    TOTAL_PERCENT=$(awk "BEGIN {printf \"%.1f\", ($TOTAL_SAVED/$TOTAL_ORIG_SIZE)*100}")
else
    TOTAL_PERCENT="0.0"
fi

echo
echo "=========================================="
echo "COMPRESSION PHASE COMPLETED"
echo "=========================================="
echo "Total Time Elapsed : $(format_time "$TOTAL_ELAPSED")"
echo "Processed Videos   : $COUNT"
echo "Skipped Videos     : $SKIPPED"
echo "------------------------------------------"
echo "Total Original Space : $(numfmt --to=iec-i --suffix=B "$TOTAL_ORIG_SIZE")"
echo "Total Optimized Space: $(numfmt --to=iec-i --suffix=B "$TOTAL_SMOL_SIZE")"
echo "Total Storage Saved  : $(numfmt --to=iec-i --suffix=B "$TOTAL_SAVED") (${TOTAL_PERCENT}% reduction)"
echo "=========================================="

queue_len=${#DELETION_QUEUE[@]}
if [[ $queue_len -gt 0 ]]; then
    echo
    echo "Ready to delete $queue_len original source files that were successfully replaced."
    read -rp "Delete all $queue_len original files now? [y/N] " FINAL_CONFIRM
    if [[ "$FINAL_CONFIRM" =~ ^[Yy]$ ]]; then
        echo "Deleting original files..."
        for f in "${DELETION_QUEUE[@]}"; do
            rm -f "$f"
        done
        echo "Cleanup complete! Only optimized (_smol.mp4) files remain."
    else
        echo "Cleanup cancelled. Both versions have been preserved."
    fi
else
    echo "No files queued for deletion."
fi
