#!/bin/zsh
# Stage the two public Mac assets only after assessing the app inside the DMG.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { print -u2 -- "$*"; exit 1; }
[[ $# == 2 && $1 =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && $2 =~ '^[0-9]+$' ]] ||
    fail 'Usage: Packaging/release-assets.sh VERSION BUILD'
name="FilmDragon-$1-$2"
dir="dist/Apple-$1-$2"
[[ -s "$dir/builds.tsv" ]] || fail 'No notarized build record. Run Packaging/build.sh notarize export.'
IFS=$'\t' read -r utc version build revision file sha < <(tail -1 "$dir/builds.tsv")
[[ "$version" == "$1" && "$build" == "$2" && "$file" == "$name-notarized.dmg" ]] || fail 'Wrong DMG record.'
[[ $(git rev-parse "v$version-build.$build^{commit}") == "$revision" ]] || fail 'Source tag mismatch.'
awk -F '\t' -v v="$version" -v b="$build" -v r="$revision" \
    '$2==v && $3==b && $4==r {found=1} END {exit !found}' dist/builds.tsv || fail 'Missing original build.'
work=$(mktemp -d "$PWD/.build/release.XXXXXX")
mounted=''
cleanup() {
    if [[ -n $mounted ]]; then hdiutil detach -quiet "$work/disk" || return 1; fi
    rm -rf "$work/assets"
    rmdir "$work/disk" "$work"
}
trap cleanup EXIT
mkdir "$work/disk" "$work/assets"
image="$work/assets/FilmDragon.dmg"
cp "$dir/$file" "$image"
[[ "$(shasum -a 256 "$image" | cut -d' ' -f1)" == "$sha" ]] || fail 'DMG checksum mismatch.'
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/disk" "$image" || fail 'Cannot mount DMG.'
mounted=yes
app="$work/disk/FilmDragon.app"
plist="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == studio.filmdragon.raw ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$plist") == "$version" ]]
[[ $(plutil -extract CFBundleVersion raw "$plist") == "$build" ]]
[[ $(plutil -extract FilmDragonRevision raw "$plist") == "$revision" ]]
codesign --verify --strict --deep --all-architectures "$app"
xcrun stapler validate "$app" >&2
spctl --assess --type execute "$app"
syspolicy_check distribution "$app" >&2
git archive --format=zip --prefix=FilmDragon/ "$revision" | cmp - "$work/disk/$name-source.zip"
git show "$revision:LICENSE" | cmp - "$work/disk/LICENSE.txt"
git show "$revision:Sources/FilmCore/Tables/NOTICE.txt" | cmp - "$work/disk/NOTICE.txt"
hdiutil detach -quiet "$work/disk"
mounted=''
(cd "$work/assets" && shasum -a 256 FilmDragon.dmg > FilmDragon.dmg.sha256 && shasum -a 256 -c FilmDragon.dmg.sha256 >&2)
trap - EXIT
rmdir "$work/disk"
print -r -- "$work/assets"
