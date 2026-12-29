#!/bin/zsh
# Exercise the local packaging path against a clean build. No Apple account needed.
set -euo pipefail
cd "$(dirname "$0")/../.."
export GIT_DIR=$(git rev-parse --absolute-git-dir)
testdir=$(mktemp -d "$PWD/.build/test-notarize.XXXXXX")
trap 'rm -rf "$testdir"' EXIT
mkdir "$testdir"/{Packaging,dist,stub}
cp Packaging/{build,notarize,release-assets}.sh "$testdir/Packaging/"
cp dist/builds.tsv "$testdir/dist/"
IFS=$'\t' read -r utc version number revision file hash < <(tail -1 dist/builds.tsv)
cp "dist/$file" "$testdir/dist/"
cd "$testdir"
export GIT_WORK_TREE="$PWD"
export PATH="$PWD/stub:$PATH"
cat > stub/xcodebuild <<'STUB'
#!/bin/zsh
set -eu
[[ $1 == -exportArchive && $2 == -archivePath && $4 == -exportOptionsPlist && $8 == -allowProvisioningUpdates ]]
cp "$5" stub/submitted.plist
STUB
chmod +x stub/xcodebuild
[[ $(command -v xcodebuild) == "$PWD/stub/xcodebuild" ]]

reject() {
    local expected="$1"
    shift
    if Packaging/build.sh notarize "$@" > rejection.log 2>&1; then
        print -u2 "Expected rejection for $*"
        exit 1
    fi
    grep -Fq "$expected" rejection.log
}
reject Usage submit invalid
Packaging/build.sh notarize prepare
archive="dist/FilmDragon-$version-$number.xcarchive"
[[ $(plutil -extract ApplicationProperties.CFBundleVersion raw "$archive/Info.plist") == "$number" ]]
Packaging/build.sh notarize submit AAAAAAAAAA
[[ $(plutil -extract method raw stub/submitted.plist) == developer-id ]]
[[ $(plutil -extract destination raw stub/submitted.plist) == upload ]]
[[ $(plutil -extract signingStyle raw stub/submitted.plist) == automatic ]]
[[ $(plutil -extract manageAppVersionAndBuildNumber raw stub/submitted.plist) == false ]]
plutil -insert Distributions -json '[{}]' "$archive/Info.plist"
reject 'has a submission' submit AAAAAAAAAA
mkdir "dist/Apple-$version-$number"
reject 'Already exported' export
# Renaming a local DMG and copying its checksum must not permit publishing it.
dir="dist/Apple-$version-$number"
name="FilmDragon-$version-$number-notarized.dmg"
cp "dist/$file" "$dir/$name"
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$utc" "$version" "$number" "$revision" "$name" "$hash" > "$dir/builds.tsv"
if Packaging/release-assets.sh "$version" "$number" > staged.log 2> rejection.log; then
    print -u2 'An app without a notarization ticket was staged'
    exit 1
fi
[[ ! -s staged.log && -z "$(find .build -name "release.*" -type d)" ]]
rm -r "$dir"
echo 'test' >> "dist/$file"
reject 'checksum mismatch' prepare
print 'Notarization packaging checks passed.'
