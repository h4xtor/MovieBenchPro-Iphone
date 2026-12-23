#!/usr/bin/env bash
# Regenerates every fixture in this folder from scratch.
#
#   ./generer.sh            build all files
#   FONT=/path/to/font.ttf ./generer.sh
#
# Needs: ffmpeg (with libx264 and drawtext) and iconv. Nothing here comes from
# anywhere else than this script: black frames, a generated beep and the Danish
# lines below.
set -euo pipefail

cd "$(dirname "$0")"

FFMPEG="${FFMPEG:-ffmpeg}"
ICONV="${ICONV:-iconv}"

# --- Font for drawtext -------------------------------------------------------
# The clock is drawn with whatever TrueType/OpenType font is present. Override
# with FONT=... on a machine that keeps fonts somewhere unusual.
find_font() {
    local candidate
    for candidate in \
        "${FONT:-}" \
        "/System/Library/Fonts/Supplemental/Arial.ttf" \
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf" \
        "/System/Library/Fonts/Helvetica.ttc" \
        "/Library/Fonts/Arial.ttf" \
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" \
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf" \
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf" \
        "C:/Windows/Fonts/arial.ttf" \
        "C:/Windows/Fonts/arialbd.ttf" \
        "/c/Windows/Fonts/arial.ttf" \
        "/c/Windows/Fonts/arialbd.ttf"; do
        if [ -n "$candidate" ] && [ -f "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

FONT_FILE="$(find_font)" || {
    echo "Ingen skrifttype fundet til drawtext. Saet FONT=/sti/til/font.ttf" >&2
    exit 1
}

# --- The 60 Danish lines, one per second of the clock ------------------------
# Line index i covers [i*1000, (i+1)*1000) ms and matches the second shown in
# the burned-in clock at that moment.
LINES=(
    "Sekund nul. Vi starter roligt."
    "Et sekund. Øjnene åbner sig."
    "To sekunder. Ægget er blødt."
    "Tre sekunder. Åen løber stille."
    "Fire sekunder. Øen sover endnu."
    "Fem sekunder. Æblerne er sure."
    "Seks sekunder. Årstiden skifter."
    "Syv sekunder. Ørnen flyver højt."
    "Otte sekunder. Ærterne er grønne."
    "Ni sekunder. Ånden er rolig."
    "Ti sekunder. Østen er lys."
    "Elleve sekunder. Ændringen er sket."
    "Tolv sekunder. Åen spejler skyer."
    "Tretten sekunder. Øjnene følger uret."
    "Fjorten sekunder. Æsken er lukket."
    "Femten sekunder. Åbent vindue."
    "Seksten sekunder. Ørkenen er tør."
    "Sytten sekunder. Ægget er kogt."
    "Atten sekunder. Årsagen er klar."
    "Nitten sekunder. Øvelse gør mester."
    "Tyve sekunder. Ærlig tale."
    "Enogtyve sekunder. Ånden letter."
    "Toogtyve sekunder. Ønsket går i opfyldelse."
    "Treogtyve sekunder. Ændringer sker."
    "Fireogtyve sekunder. Åbningen er fri."
    "Femogtyve sekunder. Øjeblikket er nu."
    "Seksogtyve sekunder. Æblet er rødt."
    "Syvogtyve sekunder. Åen er dyb."
    "Otteogtyve sekunder. Øen er stille."
    "Niogtyve sekunder. Ærterne koger."
    "Tredive sekunder. Årstiden er dansk."
    "Enogtredive sekunder. Øjnene smiler."
    "Toogtredive sekunder. Æsken er tung."
    "Treogtredive sekunder. Åbningen venter."
    "Fireogtredive sekunder. Ørnen lander."
    "Femogtredive sekunder. Æblet falder."
    "Seksogtredive sekunder. Åen glider forbi."
    "Syvogtredive sekunder. Øen kalder."
    "Otteogtredive sekunder. Ærlighed varer."
    "Niogtredive sekunder. Ånden er fri."
    "Fyrre sekunder. Øjeblikket holder."
    "Enogfyrre sekunder. Ændringen kommer."
    "Toogfyrre sekunder. Åen er kold."
    "Treogfyrre sekunder. Østen bliver rød."
    "Fireogfyrre sekunder. Ægget er blødt."
    "Femogfyrre sekunder. Åbent landskab."
    "Seksogfyrre sekunder. Øjnene hviler."
    "Syvogfyrre sekunder. Æsken er tom."
    "Otteogfyrre sekunder. Årstiden går."
    "Niogfyrre sekunder. Øen sover."
    "Halvtreds sekunder. Æblerne modner."
    "Enoghalvtreds sekunder. Åen løber."
    "Tooghalvtreds sekunder. Ørnen svæver."
    "Treoghalvtreds sekunder. Ændringen består."
    "Fireoghalvtreds sekunder. Ånden samler sig."
    "Femoghalvtreds sekunder. Øjnene lukkes."
    "Seksoghalvtreds sekunder. Ægget er spist."
    "Syvoghalvtreds sekunder. Åen er stille."
    "Otteoghalvtreds sekunder. Øen er mørk."
    "Nioghalvtreds sekunder. Året er omme."
)

if [ "${#LINES[@]}" -ne 60 ]; then
    echo "Forventede 60 linjer, har ${#LINES[@]}" >&2
    exit 1
fi

# --- Text fixtures -----------------------------------------------------------
ts_srt() { # index -> HH:MM:SS,mmm
    local ms="$1"
    printf '%02d:%02d:%02d,%03d' $((ms / 3600000)) $(((ms / 60000) % 60)) $(((ms / 1000) % 60)) $((ms % 1000))
}
ts_vtt() {
    local ms="$1"
    printf '%02d:%02d:%02d.%03d' $((ms / 3600000)) $(((ms / 60000) % 60)) $(((ms / 1000) % 60)) $((ms % 1000))
}

build_srt() {
    local i start end
    for ((i = 0; i < 60; i++)); do
        start=$((i * 1000))
        end=$(((i + 1) * 1000))
        printf '%d\n%s --> %s\n%s\n\n' "$((i + 1))" "$(ts_srt "$start")" "$(ts_srt "$end")" "${LINES[$i]}"
    done
}

build_vtt() {
    local i start end
    printf 'WEBVTT\n\n'
    for ((i = 0; i < 60; i++)); do
        start=$((i * 1000))
        end=$(((i + 1) * 1000))
        printf '%s --> %s\n%s\n\n' "$(ts_vtt "$start")" "$(ts_vtt "$end")" "${LINES[$i]}"
    done
}

echo "Skriver tekstfiler..."
build_srt > tekst.srt                                                   # UTF-8, no BOM
build_vtt | "$ICONV" -f UTF-8 -t UTF-16LE > tekst-utf16.body            # UTF-16LE body
printf '\377\376' > tekst-utf16.vtt                                     # FF FE BOM
cat tekst-utf16.body >> tekst-utf16.vtt
rm -f tekst-utf16.body
build_srt | "$ICONV" -f UTF-8 -t WINDOWS-1252 > tekst-1252.srt         # Windows-1252
: > tekst-tom.srt                                                       # 0 bytes

cat > tekst-affald.srt <<'JUNK'
volapyk uden tidsstempler
denne fil indeholder ingen gyldige cues

bare mere tekst
og lidt tal 12345
JUNK

# --- Video fixtures ----------------------------------------------------------
# 320x240 keeps the encoder from spending bytes on detail; black background,
# one huge white second counter in the middle, a short 880 Hz beep every second.
WIDTH=320
HEIGHT=240
FONTSIZE=120
printf -v FONT_ESCAPED '%s' "${FONT_FILE//:/\\:}"

make_clip() { # output duration fps audio_bitrate video_crf
    local out="$1" duration="$2" fps="$3" audio_kbps="$4" crf="$5"
    echo "Bygger $out (${duration}s)..."
    "$FFMPEG" -y -hide_banner -loglevel error \
        -f lavfi -i "color=c=black:s=${WIDTH}x${HEIGHT}:r=${fps}:d=${duration}" \
        -f lavfi -i "aevalsrc=0.6*sin(2*PI*880*t)*lt(mod(t\,1)\,0.07):s=8000:d=${duration}" \
        -vf "drawtext=fontfile='${FONT_ESCAPED}':text='%{eif\\:t\\:d}':fontsize=${FONTSIZE}:fontcolor=white:x=(w-text_w)/2:y=(h-text_h)/2" \
        -t "$duration" \
        -c:v libx264 -preset veryslow -crf "$crf" -g "$((fps * 10))" -pix_fmt yuv420p \
        -c:a aac -b:a "${audio_kbps}k" -ac 1 -ar 8000 \
        -movflags +faststart \
        "$out"
}

make_clip ur.mp4 60 10 8 51
make_clip ur.mov 20 10 8 51

echo
echo "Færdige filer:"
ls -l ur.mp4 ur.mov tekst.srt tekst-utf16.vtt tekst-1252.srt tekst-tom.srt tekst-affald.srt
