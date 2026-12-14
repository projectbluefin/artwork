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
        ffmpeg -loglevel error -y -i "$png" -c:v libaom-av1 -crf 30 -preset 6 - still-picture=1 "${DEST}/kde/${stem}.avif" 2>/dev/null || \
          ffmpeg -loglevel error -y -i "$png" "${DEST}/kde/${stem}.avif"
    done
done
[ "$(find "${DEST}/png" -name '*.png' | wc -l)" -gt 0 ] || { echo "No PNGs produced" >&2; exit 1; }
[ "$(find "${DEST}/kde" -name '*.avif' | wc -l)" -gt 0 ] || { echo "No AVIFs produced" >&2; exit 1; }
tar --zstd -C "${DEST}/png" -cf "${DEST}/bluefin-wallpapers-extra-png.tar.zstd" .
tar --zstd -C "${DEST}/kde" -cf "${DEST}/bluefin-wallpapers-extra-kde.tar.zstd" .
echo "Packaged $(find "${DEST}/png" -type f | wc -l) PNGs into ${DEST}/bluefin-wallpapers-extra-png.tar.zstd"
echo "Packaged $(find "${DEST}/kde" -type f | wc -l) AVIFs into ${DEST}/bluefin-wallpapers-extra-kde.tar.zstd"
