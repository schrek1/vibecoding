#!/usr/bin/env bash
set -euo pipefail

GOOGLE_HOME="https://www.google.com/?hl=en"
GOOGLE_BASE="https://www.google.com"

out_dir="."
if [[ $# -eq 1 ]]; then
  out_dir="$1"
elif [[ $# -eq 2 && "$1" == "--out" ]]; then
  out_dir="$2"
elif [[ $# -gt 0 ]]; then
  echo "Usage: $0 [outputDir] or $0 --out <outputDir>" >&2
  exit 1
fi

today="$(date +%F)"
target="${out_dir%/}/google_doodle_${today}.gif"

if [[ -f "$target" ]]; then
  echo "Already exists: $target"
  exit 0
fi

mkdir -p "$out_dir"

html="$(curl -fsSL -A 'Mozilla/5.0 (compatible; DoodleFetcher/1.0)' "$GOOGLE_HOME")"

doodle_path="$(printf '%s' "$html" | grep -Eo '(/logos/doodles/[^"'"'"'\\s>]+)' | head -n 1 || true)"
inline_svg="$(printf '%s' "$html" | grep -Eo '<div class="k1zIA rSk4se">.*<svg[^>]*>.*</svg>' | sed -E 's/.*(<svg[^>]*>.*<\/svg>).*/\1/' | head -n 1 || true)"
if [[ -z "${inline_svg:-}" ]]; then
  inline_svg="$(printf '%s' "$html" | grep -Eo '<svg[^>]*>.*</svg>' | head -n 1 || true)"
fi
inline_img="$(printf '%s' "$html" | grep -Eo '<div class="k1zIA rSk4se">.*<img[^>]*src="[^"]+"' | sed -E 's/.*src="([^"]+)".*/\1/' | head -n 1 || true)"
if [[ -z "${inline_img:-}" ]]; then
  hplogo_tag="$(printf '%s' "$html" | grep -Eo '<img[^>]*id="hplogo"[^>]*>' | head -n 1 || true)"
  if [[ -n "${hplogo_tag:-}" ]]; then
    inline_img="$(printf '%s' "$hplogo_tag" | sed -E 's/.*src="([^"]+)".*/\1/')"
  fi
fi

tmp_source="$(mktemp)"
trap 'rm -f "$tmp_source"' EXIT

if [[ -n "${doodle_path:-}" ]]; then
  doodle_url="$GOOGLE_BASE$doodle_path"
  doodle_url="${doodle_url//&amp;/&}"

  curl -fsSL -A 'Mozilla/5.0 (compatible; DoodleFetcher/1.0)' -o "$tmp_source" "$doodle_url"

  ext="${doodle_url%%\?*}"
  ext="${ext##*.}"
  ext="${ext,,}"
  if [[ "$ext" == "gif" ]]; then
    mv -f "$tmp_source" "$target"
    trap - EXIT
    echo "Saved GIF: $target"
    exit 0
  fi
elif [[ -n "${inline_svg:-}" ]]; then
  mv -f "$tmp_source" "${tmp_source}.svg"
  tmp_source="${tmp_source}.svg"
  printf '%s' "$inline_svg" > "$tmp_source"
elif [[ -n "${inline_img:-}" ]]; then
  if [[ "$inline_img" == /* ]]; then
    inline_img="$GOOGLE_BASE$inline_img"
  elif [[ "$inline_img" == //* ]]; then
    inline_img="https:$inline_img"
  fi
  inline_img="${inline_img//&amp;/&}"
  curl -fsSL -A 'Mozilla/5.0 (compatible; DoodleFetcher/1.0)' -o "$tmp_source" "$inline_img"
else
  echo "ERROR: Failed to find a doodle URL, inline SVG, or logo image on the Google homepage." >&2
  exit 1
fi

if command -v magick >/dev/null 2>&1; then
  magick "$tmp_source" "$target"
elif command -v convert >/dev/null 2>&1; then
  convert "$tmp_source" "$target"
else
  echo "ERROR: Conversion to GIF failed. Ensure ImageMagick is installed and on PATH." >&2
  exit 1
fi

echo "Converted and saved GIF: $target"
