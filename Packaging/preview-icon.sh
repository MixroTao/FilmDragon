#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
tool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
mkdir -p dist/Icons
for appearance in Default Dark ClearLight ClearDark TintedLight TintedDark; do
  "$tool" Packaging/FilmDragon.icon --export-preview macOS "$appearance" 1024 1024 1 "dist/Icons/$appearance.png"
done
for size in 16 32 64 128 256; do
  "$tool" Packaging/FilmDragon.icon --export-preview macOS Default $size $size 1 "dist/Icons/FilmDragon-$size.png"
done
