#!/bin/bash

# ============================================================
# Interactive WAV → FLAC encoder with navigation
# ============================================================

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 BASE_SRC"
    exit 1
fi

BASE_SRC="$1"
CURRENT_DIR="$BASE_SRC"

# Local staging folder
LOCAL_STAGE="/home/pi/tmp_music"

# Show instructions once
echo "Interactive encoder:"
echo "Numbers -> navigate into subfolder"
echo "e -> encode current folder"
echo "u -> go up"
echo "q -> quit"
echo

while true; do
    echo
    echo "Current folder: $CURRENT_DIR"

    # List subdirectories
    mapfile -t DIRS < <(find "$CURRENT_DIR" -maxdepth 1 -mindepth 1 -type d | sort)

    if [ "${#DIRS[@]}" -eq 0 ]; then
        echo "No subdirectories."
        WAV_COUNT=$(find "$CURRENT_DIR" -type f -name "*.wav" | wc -l)
        echo "This folder contains $WAV_COUNT WAV file(s)."
    else
        echo "Subdirectories:"
        for i in "${!DIRS[@]}"; do
            echo "$i) ${DIRS[$i]##*/}"
        done
    fi

    read -rp "> " INPUT

    case "$INPUT" in
        q)
            echo "Exiting."
            exit 0
            ;;
        u)
            if [ "$CURRENT_DIR" != "$BASE_SRC" ]; then
                CURRENT_DIR=$(dirname "$CURRENT_DIR")
            else
                echo "Already at base folder."
            fi
            ;;
        n|p)
            # Get parent directory
            PARENT=$(dirname "$CURRENT_DIR")
        
            # If already at BASE, stay safe
            if [ "$CURRENT_DIR" = "$BASE_SRC" ]; then
                echo "No sibling navigation at base level."
                continue
            fi
        
            # List siblings (folders in parent)
            mapfile -t SIBLINGS < <(find "$PARENT" -maxdepth 1 -mindepth 1 -type d | sort)
        
            # Find current index
            CURRENT_INDEX=-1
            for i in "${!SIBLINGS[@]}"; do
                if [ "${SIBLINGS[$i]}" = "$CURRENT_DIR" ]; then
                    CURRENT_INDEX=$i
                    break
                fi
            done
        
            if [ "$CURRENT_INDEX" -eq -1 ]; then
                echo "Error: current folder not found among siblings."
                continue
            fi
        
            TOTAL=${#SIBLINGS[@]}
        
            if [ "$INPUT" = "n" ]; then
                NEXT_INDEX=$(( (CURRENT_INDEX + 1) % TOTAL ))
            else
                NEXT_INDEX=$(( (CURRENT_INDEX - 1 + TOTAL) % TOTAL ))
            fi
        
            CURRENT_DIR="${SIBLINGS[$NEXT_INDEX]}"
            ;;
        e)
            read -e -rp "Enter destination folder: " DEST

            #remove trailing slashes
            DEST="${DEST%/}"
            BASE_SRC="${BASE_SRC%/}"
            #extract relative path
            REL_PATH="${CURRENT_DIR#$BASE_SRC/}"
            #build destination path
            FULL_DEST="$DEST/$REL_PATH"

            read -rp "Confirm destination '$FULL_DEST'? (y/n) " CONFIRM
            [[ ! "$CONFIRM" =~ ^[Yy]$ ]] && continue

            # STAGING
            STAGE="$LOCAL_STAGE/$REL_PATH"
            echo "Staging: $STAGE"
            mkdir -p "$STAGE"

            echo "Syncing source → local..."
            rsync -avz "$CURRENT_DIR/" "$STAGE/"

            # CONVERSION
            echo "Converting WAV → FLAC..."

            find "$STAGE" -type f -name "*.wav" -print0 | while IFS= read -r -d '' f; do
                rel_file="${f#$STAGE/}"
                out="$STAGE/${rel_file%.wav}.flac"

                if [ -f "$out" ]; then
                    echo "Skipping: $rel_file"
                    continue
                fi

                echo "Converting: $rel_file"

                ffmpeg -nostdin -i "$f" -map_metadata 0 "$out" -y -loglevel error || {
                    echo "ERROR converting: $f"
                    rm -f "$out"
                }
            done

            # SYNC TO DESTINATION
            echo "Syncing FLAC to destination..."
            mkdir -p "$FULL_DEST"
            rsync -av --exclude='*.wav' "$STAGE/" "$FULL_DEST/"

            # CLEANUP
            echo "Cleaning staging WAV files..."
            find "$STAGE" -type f -name "*.wav" -delete
            echo "Done!"
            ;;
        [0-9]*)
            NUM="$INPUT"
            if [ "$NUM" -ge 0 ] && [ "$NUM" -lt "${#DIRS[@]}" ]; then
                CURRENT_DIR="${DIRS[$NUM]}"
            else
                echo "Invalid selection."
            fi
            ;;
        *)
            echo "Unknown input."
            ;;
    esac
done
