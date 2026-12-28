#!/usr/bin/env bash
# Package the Bluefin extra wallpapers into the GNOME tarball consumed by
# the projectbluefin/tap `bluefin-wallpapers-extra` cask.
# Layout: images/<files> + gnome-background-properties/<wp>.xml
set -euo pipefail

DEST="${1:-dist/extra}"
WALLPAPERS=(dusk prey huntress tenacious-pterosaur leaf-collector duality eyes lazy-days)

rm -rf "${DEST}"
mkdir -p "${DEST}/gnome/images" "${DEST}/gnome/gnome-background-properties"

for wp in "${WALLPAPERS[@]}"; do
    src="wallpapers/${wp}"
    found=0
    for f in "${src}"/*.svg "${src}"/*.jxl "${src}"/*.xml; do
        [ -f "$f" ] || continue
        cp -p "$f" "${DEST}/gnome/images/"
        found=1
    done
    [ "$found" -eq 1 ] || { echo "No images for ${wp}" >&2; exit 1; }
    cp -p "${src}"/gnome/gnome-background-properties/*.xml "${DEST}/gnome/gnome-background-properties/"
done

# Every file referenced by the properties must ship in the tarball; the cask
# links images/<name>[-day|-night].* into backgrounds/bluefin/<name>/.
for props in "${DEST}"/gnome/gnome-background-properties/*.xml; do
    target=$(sed -n 's|.*<filename>~/.local/share/backgrounds/bluefin/[^/]*/\([^<]*\)</filename>.*|\1|p' "$props")
    [ -f "${DEST}/gnome/images/${target}" ] || { echo "${props} references missing ${target}" >&2; exit 1; }
done

tar --zstd -C "${DEST}/gnome" -cf "${DEST}/bluefin-wallpapers-extra-gnome.tar.zstd" images gnome-background-properties
echo "Packaged $(find "${DEST}/gnome" -type f | wc -l) files into ${DEST}/bluefin-wallpapers-extra-gnome.tar.zstd"

# Plain-PNG and KDE bundles (#27): the homebrew-tap cask selects per desktop
# (KDE -> kde tarball, anything else -> png tarball), matching the layout the
# previous ublue-os cask consumed: flat image files, no directories. Sources
# are SVG/JXL, so convert: svg -> png (rsvg-convert), jxl -> png (djxl), and
# png -> avif for KDE (ffmpeg, as the old bundle shipped AVIF).
for tool in djxl rsvg-convert ffmpeg; do
    command -v "${tool}" >/dev/null 2>&1 || { echo "Missing required tool: ${tool} (see .github/workflows/bluefin-wallpapers-extra.yml)" >&2; exit 1; }
done
# AVIF encode: libsvtav1 is ~6x faster than libaom-av1 on full-res stills
# (measured ~12s vs ~71s per 5461x3549 image) and ships with ubuntu ffmpeg.
# libsvtav1 encodes yuv420, so dimensions are scaled to even (<=1px crop).
# Fall back to libaom-av1 only when libsvtav1 is unavailable. Either path
# fails loudly; never mask an encode error with a silent default encode.
ENCODERS="$(ffmpeg -hide_banner -encoders 2>/dev/null)"
if grep -q 'libsvtav1' <<< "${ENCODERS}"; then
    AVIF_ENCODER=libsvtav1
elif grep -q 'libaom-av1' <<< "${ENCODERS}"; then
    AVIF_ENCODER=libaom-av1
else
    echo "Missing required AVIF encoder: libsvtav1 or libaom-av1 (see .github/workflows/bluefin-wallpapers-extra.yml)" >&2
    exit 1
fi
mkdir -p "${DEST}/png" "${DEST}/kde"
for wp in "${WALLPAPERS[@]}"; do
    src="wallpapers/${wp}"
    for f in "${src}"/*.svg "${src}"/*.jxl; do
        [ -f "$f" ] || continue
        base="$(basename "$f")"
        stem="${base%.*}"
        png="${DEST}/png/${stem}.png"
        case "$f" in
            *.svg) rsvg-convert --output "$png" "$f" ;;
            *.jxl) djxl "$f" "$png" >/dev/null ;;
        esac
        if [ "${AVIF_ENCODER}" = libsvtav1 ]; then
            ffmpeg -loglevel error -y -i "$png" -vf "scale='trunc(iw/2)*2':'trunc(ih/2)*2'" \
              -c:v libsvtav1 -crf 32 -preset 8 "${DEST}/kde/${stem}.avif"
        else
            ffmpeg -loglevel error -y -i "$png" -c:v libaom-av1 -crf 30 -preset 6 -still-picture 1 "${DEST}/kde/${stem}.avif"
        fi
    done
done
[ "$(find "${DEST}/png" -name '*.png' | wc -l)" -gt 0 ] || { echo "No PNGs produced" >&2; exit 1; }
[ "$(find "${DEST}/kde" -name '*.avif' | wc -l)" -gt 0 ] || { echo "No AVIFs produced" >&2; exit 1; }
tar --zstd -C "${DEST}/png" -cf "${DEST}/bluefin-wallpapers-extra-png.tar.zstd" .
tar --zstd -C "${DEST}/kde" -cf "${DEST}/bluefin-wallpapers-extra-kde.tar.zstd" .
echo "Packaged $(find "${DEST}/png" -type f | wc -l) PNGs into ${DEST}/bluefin-wallpapers-extra-png.tar.zstd"
echo "Packaged $(find "${DEST}/kde" -type f | wc -l) AVIFs into ${DEST}/bluefin-wallpapers-extra-kde.tar.zstd"
