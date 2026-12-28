#!/bin/zsh
# Produce a local Universal app and a self-contained distribution image.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} == ios ]]; then
    exec /bin/zsh Packaging/archive-ios.sh
fi
if [[ ${1:-} == notarize ]]; then
    shift
    exec /bin/zsh Packaging/notarize.sh "$@"
fi
mkdir -p .build dist
zmodload zsh/system
: >> .build/package.lock
zsystem flock -t 300 -f lockfd .build/package.lock
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$work"' EXIT

# Strip the linker's debug map before signing. It records absolute source and object paths.
xcodebuild -quiet -project FilmDragon.xcodeproj -scheme FilmDragon -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$PWD/.build/Xcode" \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=debugging build
image="$work/image"
app="$image/FilmDragon.app"
mkdir "$image"
ditto .build/Xcode/Build/Products/Release/FilmDragon.app "$app"
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
revision=$(plutil -extract FilmDragonRevision raw "$plist")
utc=$(plutil -extract FilmDragonBuiltUTC raw "$plist")
name="FilmDragon-$version-$build"
dmg="$name.dmg"
if [[ -e "dist/$dmg" ]]; then
    print -u2 "Build already exists at dist/$dmg"
    exit 1
fi

codesign --verify --deep --strict --all-architectures "$app"
executable="$app/Contents/MacOS/FilmDragon"
# Check each slice separately for compatibility with Xcode 27 lipo.
lipo "$executable" -verify_arch arm64
lipo "$executable" -verify_arch x86_64
if LC_ALL=C /usr/bin/grep -aFq -e "$PWD/" -e "$HOME/" -e '/Users/' -e '/var/folders/' "$executable"; then
    print -u2 "Local build paths found in FilmDragon. Refusing to package."
    exit 1
else
    # grep returns 1 for a clean binary. A read error must also stop packaging.
    [[ $? == 1 ]] || exit 1
fi
resources="$app/Contents/Resources"
test -s "$resources/Assets.car"
test -s "$resources/FilmDragon.icns"
test "$(plutil -extract CFBundleIconName raw "$plist")" = FilmDragon
test "$(plutil -extract NSAccentColorName raw "$plist")" = FilmBase
for resource in Sources/FilmCore/Tables/*; do
    cmp "$resource" "$resources/Tables/${resource:t}"
done
for locale in en zh-Hans; do
    plutil -lint "$resources/$locale.lproj/Localizable.strings"
done

# A clean build carries exactly its Git tree. A modified working copy or
# unpacked source distribution carries its local project files without a tag.
sourceZip="$image/$name-source.zip"
tag=""
if [[ $revision != source && $revision != *-dirty ]]; then
    if [[ "$(git rev-parse HEAD)" != "$revision" || -n "$(git status --porcelain)" ]]; then
        print -u2 "Sources changed during packaging. Run Packaging/build.sh again."
        exit 1
    fi
    git archive --format=zip --prefix="FilmDragon/" -o "$sourceZip" "$revision"
    tag="v$version-build.$build"
else
    mkdir "$work/FilmDragon"
    rsync -a --exclude xcuserdata --exclude '*.xcuserstate' --exclude .DS_Store \
        .gitignore LICENSE README.md Package.swift Localizable.xcstrings \
        Checks Docs FilmDragon.xcodeproj Packaging Sources Tests "$work/FilmDragon/"
    ditto -c -k --norsrc --keepParent "$work/FilmDragon" "$sourceZip"
fi
unzip -tq "$sourceZip"
unzip -p "$sourceZip" FilmDragon/LICENSE | cmp - LICENSE
unzip -p "$sourceZip" FilmDragon/Packaging/stamp-version.sh | cmp - Packaging/stamp-version.sh
cp LICENSE "$image/LICENSE.txt"
cp "$resources/Tables/NOTICE.txt" "$image/NOTICE.txt"
ln -s /Applications "$image/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "FilmDragon $version ($build)" \
    -srcfolder "$image" "$work/$dmg"
hdiutil verify -quiet "$work/$dmg"
sha=$(shasum -a 256 "$work/$dmg" | cut -d' ' -f1)
printf '%s  %s\n' "$sha" "$dmg" > "$work/$dmg.sha256"

if [[ -e dist/FilmDragon.app ]]; then mv dist/FilmDragon.app "$work/previous.app"; fi
mv "$app" dist/FilmDragon.app
mv "$work/$dmg" "$work/$dmg.sha256" dist/
if [[ ! -s dist/builds.tsv ]]; then
    printf 'utc\tversion\tbuild\trevision\tfile\tsha256\n' > dist/builds.tsv
fi
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$utc" "$version" "$build" "$revision" "$dmg" "$sha" >> dist/builds.tsv
if [[ -n $tag ]]; then
    if git var GIT_COMMITTER_IDENT >/dev/null 2>&1; then
        git tag -a "$tag" "$revision" -m "$dmg" -m "Built $utc" -m "SHA-256 $sha"
    else
        git tag "$tag" "$revision"
    fi
fi
print "FilmDragon $version ($build)  $revision"
print "$PWD/dist/$dmg"
print "SHA-256  $sha"
