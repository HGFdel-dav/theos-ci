#!/bin/bash
# Draws SwapTune's package icon as a palette PNG with nothing but bash, od and gzip.
# usage: bash mkicon.sh [out.png] [size]
set -euo pipefail

OUT=${1:-package-icon.png}
W=${2:-180}
H=$W

# geometry, in fractions of the canvas so any size works
R=$(( W * 26 / 100 ))                 # corner radius
SHAFT=$(( W * 9 / 200 ))              # arrow shaft half thickness
HEADL=$(( W * 26 / 180 ))             # arrow head length
HEADH=$(( W * 21 / 180 ))             # arrow head half height
TAIL=$(( W * 44 / 180 ))              # arrow tail x
TIP=$(( W * 136 / 180 ))              # arrow tip x
CY1=$(( W * 68 / 180 ))
CY2=$(( W * 112 / 180 ))

WORK=$(mktemp -d "${TMPDIR:-/tmp}/mkicon.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

# ---- palette: 0 transparent, 1..12 background gradient, 13 teal, 14 coral
SHADES=12
BGR0=$(( 30 )); BGG0=$(( 36 )); BGB0=$(( 51 ))   # #1e2433 top
BGR1=$(( 15 )); BGG1=$(( 18 )); BGB1=$(( 24 ))   # #0f1218 bottom
IDX_TEAL=$(( SHADES + 1 ))
IDX_CORAL=$(( SHADES + 2 ))

PLTE=""
for (( i=0; i<SHADES; i++ )); do
  r=$(( BGR0 + (BGR1 - BGR0) * i / (SHADES - 1) ))
  g=$(( BGG0 + (BGG1 - BGG0) * i / (SHADES - 1) ))
  b=$(( BGB0 + (BGB1 - BGB0) * i / (SHADES - 1) ))
  printf -v h '\\x%02x\\x%02x\\x%02x' "$r" "$g" "$b"
  PLTE+=$h
done
PLTE+='\x2f\xd3\xbe'    # 13 teal
PLTE+='\xff\x8b\x7a'    # 14 coral
PLTE='\x00\x00\x00'$PLTE # 0 transparent entry

# ---- pixels
RAW="$WORK/raw"
: > "$RAW"
E=()
for (( i=0; i<=IDX_CORAL; i++ )); do printf -v e '\\x%02x' "$i"; E[i]=$e; done

ALL=""
for (( y=0; y<H; y++ )); do
  shade=$(( 1 + y * (SHADES - 1) / (H - 1) ))
  row='\x00'
  for (( x=0; x<W; x++ )); do
    inside=0
    if (( x >= R && x <= W - 1 - R )); then inside=1; fi
    if (( inside == 0 && y >= R && y <= H - 1 - R )); then inside=1; fi
    if (( inside == 0 )); then
      cx=$(( x < R ? R : W - 1 - R ))
      cy=$(( y < R ? R : H - 1 - R ))
      dx=$(( x - cx )); dy=$(( y - cy ))
      if (( dx * dx + dy * dy <= R * R )); then inside=1; fi
    fi
    c=0
    if (( inside == 1 )); then
      c=$shade
      # top arrow, pointing right
      if (( y >= CY1 - SHAFT && y <= CY1 + SHAFT && x >= TAIL && x <= TIP - HEADL )); then c=$IDX_TEAL; fi
      if (( x > TIP - HEADL && x <= TIP )); then
        hh=$(( HEADH * (TIP - x) / HEADL ))
        if (( y >= CY1 - hh && y <= CY1 + hh )); then c=$IDX_TEAL; fi
      fi
      # bottom arrow, pointing left
      mx=$(( W - 1 - x ))
      if (( y >= CY2 - SHAFT && y <= CY2 + SHAFT && mx >= TAIL && mx <= TIP - HEADL )); then c=$IDX_CORAL; fi
      if (( mx > TIP - HEADL && mx <= TIP )); then
        hh=$(( HEADH * (TIP - mx) / HEADL ))
        if (( y >= CY2 - hh && y <= CY2 + hh )); then c=$IDX_CORAL; fi
      fi
    fi
    row+=${E[c]}
  done
  ALL+=$row
done
printf '%b' "$ALL" > "$RAW"
rm -f "$WORK/raw.gz" 2>/dev/null || true

# ---- deflate the scanlines with gzip and keep its raw stream
gzip -9 -n -c "$RAW" > "$WORK/raw.gz"
GZ=$(wc -c < "$WORK/raw.gz")
dd if="$WORK/raw.gz" of="$WORK/defl" bs=1 skip=10 count=$(( GZ - 18 )) 2>/dev/null || true

# ---- checksums
declare -a CTAB
for (( n=0; n<256; n++ )); do
  c=$n
  for (( k=0; k<8; k++ )); do
    if (( c & 1 )); then c=$(( 0xEDB88320 ^ ( c >> 1 ) )); else c=$(( c >> 1 )); fi
  done
  CTAB[n]=$c
done

crc32file() {
  local f=$1 crc=4294967295 v line
  while read -r line; do
    for v in $line; do crc=$(( ( crc >> 8 ) ^ CTAB[ ( crc ^ v ) & 255 ] )); done
  done < <(od -An -v -tu1 "$f")
  printf '%d' $(( crc ^ 4294967295 ))
}

adler32file() {
  local f=$1 a=1 b=0 v line
  while read -r line; do
    for v in $line; do a=$(( ( a + v ) % 65521 )); b=$(( ( b + a ) % 65521 )); done
  done < <(od -An -v -tu1 "$f")
  printf '%d' $(( ( b << 16 ) | a ))
}

escfile() {
  local f=$1 out="" v h line
  while read -r line; do
    for v in $line; do printf -v h '\\x%02x' "$v"; out+=$h; done
  done < <(od -An -v -tu1 "$f")
  printf '%s' "$out"
}

be32() { printf '\\x%02x\\x%02x\\x%02x\\x%02x' $(( ( $1 >> 24 ) & 255 )) $(( ( $1 >> 16 ) & 255 )) $(( ( $1 >> 8 ) & 255 )) $(( $1 & 255 )); }

PNG="$WORK/out.png"
printf '\x89PNG\r\n\x1a\n' > "$PNG"
chunk() {
  local type=$1 data=$2 f="$WORK/cd" len crc
  printf '%s' "$type" > "$f"
  printf '%b' "$data" >> "$f"
  len=$(( $(wc -c < "$f") - 4 ))
  crc=$(crc32file "$f")
  printf '%b' "$(be32 "$len")$(printf '%s' "$type")$data$(be32 "$crc")" >> "$PNG"
}

# alpha for the palette: index 0 clear, the rest opaque (exactly one entry per colour)
trns="\\x00"
for (( i=1; i<=IDX_CORAL; i++ )); do trns+='\xff'; done

chunk IHDR "$(be32 "$W")$(be32 "$H")"'\x08\x03\x00\x00\x00'
chunk PLTE "$PLTE"
chunk tRNS "$trns"
adler=$(adler32file "$RAW")
chunk IDAT "\\x78\\x01$(escfile "$WORK/defl")$(be32 "$adler")"
chunk IEND ""

cp "$PNG" "$OUT"
printf 'wrote %s (%s bytes, %sx%s)\n' "$OUT" "$(wc -c < "$OUT")" "$W" "$H"
