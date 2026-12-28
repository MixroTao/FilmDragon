#!/bin/zsh
# Notarize a recorded Universal build without recompiling or allocating a number.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { print -u2 -- "$*"; exit 1; }
if ! [[ ( $# -eq 1 && ( $1 == prepare || $1 == export ) ) ||
        ( $# -eq 2 && $1 == submit && $2 =~ '^[A-Z0-9]{10}$' ) ]]; then
    fail 'Usage: Packaging/build.sh notarize prepare | submit TEAM_ID | export'
fi

mkdir -p .build
zmodload zsh/system
: >> .build/package.lock
zsystem flock -t 300 -f lockfd .build/package.lock
[[ -s dist/builds.tsv ]] || fail 'Run Packaging/build.sh first.'
IFS=$'\t' read -r utc version build revision file hash < <(tail -1 dist/builds.tsv)
name="FilmDragon-$version-$build"
[[ "$file" == "$name.dmg" && "$revision" =~ '^[0-9a-f]{40}$' ]] || fail 'A clean Git build is required.'
[[ $(git rev-parse "v$version-build.$build^{commit}") == "$revision" ]] || fail 'Build tag mismatch.'

archive="$PWD/dist/$name.xcarchive"
result="$PWD/dist/Apple-$version-$build"
[[ ! -e "$result" ]] || fail "Already exported to $result"
work=$(mktemp -d "$PWD/.build/notarize.XXXXXX")
# Use a private copy even when the original image is already open in Finder.
trap 'rm -rf "$work"' EXIT
mkdir "$work/mounted" "$work/image"
cp "dist/$file" "$work/input.dmg"
[[ $(shasum -a 256 "$work/input.dmg" | cut -d' ' -f1) == "$hash" ]] || fail 'Original DMG checksum mismatch.'
original="$work/FilmDragon.app"
image="$work/image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/mounted" "$work/input.dmg" ||
    fail 'Could not mount the original DMG.'
{
    ditto "$work/mounted/FilmDragon.app" "$original"
    cp "$work/mounted/$name-source.zip" "$work/mounted/LICENSE.txt" "$work/mounted/NOTICE.txt" "$image/"
} always {
    hdiutil detach -quiet "$work/mounted"
}
plist="$original/Contents/Info.plist"
codesign --verify --deep --strict --all-architectures "$original"
[[ $(plutil -extract FilmDragonRevision raw "$plist") == "$revision" ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$plist") == "$version" ]]
[[ $(plutil -extract CFBundleVersion raw "$plist") == "$build" ]]
git archive --format=zip --prefix=FilmDragon/ "$revision" | cmp - "$image/$name-source.zip"

if [[ $1 == prepare ]]; then
    [[ ! -e "$archive" ]] || fail "Archive already exists at $archive"
    temp="$work/$name.xcarchive"
    ditto "$original" "$temp/Products/Applications/FilmDragon.app"
    info="$temp/Info.plist"
    plutil -create xml1 "$info"
    plutil -insert ArchiveVersion -integer 2 "$info"
    plutil -insert CreationDate -date "$utc" "$info"
    plutil -insert Name -string FilmDragon "$info"
    plutil -insert SchemeName -string FilmDragon "$info"
    plutil -insert ApplicationProperties -json '{"ApplicationPath":"Applications/FilmDragon.app","Architectures":["arm64","x86_64"],"SigningIdentity":"-","Team":""}' "$info"
    for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
        plutil -insert "ApplicationProperties.$key" -string "$(plutil -extract "$key" raw "$plist")" "$info"
    done
    mv "$temp" "$archive"
    print -r -- "$archive"
    exit 0
fi

[[ -d "$archive" ]] || fail 'Run Packaging/build.sh notarize prepare first.'
diff -qr "$original" "$archive/Products/Applications/FilmDragon.app"
if [[ $1 == submit ]]; then
    if plutil -type Distributions.0 "$archive/Info.plist" >/dev/null 2>&1; then
        fail 'Archive has a submission. Check Xcode Organizer or run the export step.'
    fi
    exportPlist="$work/ExportOptions.plist"
    plutil -create xml1 "$exportPlist"
    plutil -insert method -string developer-id "$exportPlist"
    plutil -insert destination -string upload "$exportPlist"
    plutil -insert signingStyle -string automatic "$exportPlist"
    plutil -insert teamID -string "$2" "$exportPlist"
    plutil -insert manageAppVersionAndBuildNumber -bool NO "$exportPlist"
    xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$exportPlist" \
        -exportPath "$work/upload" -allowProvisioningUpdates
    print 'After Apple accepts the app, run Packaging/build.sh notarize export.'
    exit 0
fi

# Xcode retrieves the signed, stapled app. A pending submission is safe to retry.
out="$work/output"
xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$out"
app="$out/FilmDragon.app"
cmp "$plist" "$app/Contents/Info.plist"
diff -qr "$original/Contents/Resources" "$app/Contents/Resources"
codesign --verify --deep --strict --all-architectures "$app"
xcrun stapler validate "$app"
spctl --assess --type execute -vv "$app"
syspolicy_check distribution "$app"
ditto "$app" "$image/FilmDragon.app"
ln -s /Applications "$image/Applications"
dmg="$name-notarized.dmg"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "FilmDragon $version ($build)" \
    -srcfolder "$image" "$out/$dmg"
hdiutil verify -quiet "$out/$dmg"
(cd "$out" && shasum -a 256 "$dmg" > "$dmg.sha256" && shasum -a 256 -c "$dmg.sha256")
head -1 dist/builds.tsv > "$out/builds.tsv"
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$version" "$build" "$revision" "$dmg" \
    "$(cut -d' ' -f1 "$out/$dmg.sha256")" >> "$out/builds.tsv"
mv "$out" "$result"
print -r -- "$result/$dmg"
