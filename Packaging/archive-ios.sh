#!/bin/zsh
# For local verification. App Store and development signing use Xcode's
# automatic signing with the owner's team selected in Signing & Capabilities.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .build
work=$(mktemp -d "$PWD/.build/ios.XXXXXX")
trap 'rm -rf "$work"' EXIT
archive="$work/FilmDragon.xcarchive"
xcodebuild -quiet -project FilmDragon.xcodeproj -scheme FilmDragon-iOS -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$PWD/.build/Xcode-iOS" \
    -archivePath "$archive" CODE_SIGNING_ALLOWED=NO archive
app="$archive/Products/Applications/FilmDragon.app"
plist="$app/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
number=$(plutil -extract CFBundleVersion raw "$plist")
revision=$(plutil -extract FilmDragonRevision raw "$plist")
utc=$(plutil -extract FilmDragonBuiltUTC raw "$plist")
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == studio.filmdragon.ios ]]
[[ $(plutil -extract CFBundleDisplayName raw "$plist") == FilmDragon ]]
[[ $(plutil -extract DTPlatformName raw "$plist") == iphoneos ]]
lipo "$app/FilmDragon" -verify_arch arm64
test -s "$app/Assets.car"
test -s "$app/zh-Hans.lproj/InfoPlist.strings"
diff -qr Sources/FilmCore/Tables "$app/Tables"
if find "$app" -type f \( -iname '*.dng' -o -iname '*.heic' -o -iname '*.jpg' \) | grep -q .; then
    print -u2 'Unexpected photo in the iPhone app'
    exit 1
fi
name="FilmDragon-iOS-$version-$number-unsigned.xcarchive"
[[ ! -e dist/$name ]]
mv "$archive" "dist/$name"
if [[ ! -s dist/ios-builds.tsv ]]; then
    printf 'utc\tversion\tbuild\trevision\tarchive\n' > dist/ios-builds.tsv
fi
printf '%s\t%s\t%s\t%s\t%s\n' "$utc" "$version" "$number" "$revision" "$name" >> dist/ios-builds.tsv
print "$PWD/dist/$name"
