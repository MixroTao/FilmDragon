#!/bin/zsh
# Xcode runs this once per app build, before processing and signing Info.plist.
set -euo pipefail
cd "$SRCROOT"
product=FilmDragon
if [[ ${1:-} == ios ]]; then
    template=Packaging/iOS-Info.plist
    product=FilmDragon-iOS
    version=$MARKETING_VERSION
    number=$CURRENT_PROJECT_VERSION
else
    template=Packaging/Info.plist
    version=$(plutil -extract CFBundleShortVersionString raw "$template")
    number=$(plutil -extract CFBundleVersion raw "$template")
fi
state=.build/$product
revision=source
if [[ -e .git ]]; then
    state="$(git rev-parse --git-common-dir)/$product"
    revision=$(git rev-parse --verify HEAD)
    if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
        revision="$revision-dirty"
    fi
fi

# Serialize Debug and Release reservations across Xcode, the CLI and worktrees.
# New clones and source archives start at the template or above known build tags.
mkdir -p "$state"
zmodload zsh/system
: >> "$state/number.lock"
zsystem flock -t 30 -f lockfd "$state/number.lock"
if [[ -e .git && $product == FilmDragon ]]; then
    next=$(git tag --list 'v*-build.*' | awk -F '\\.' '/^v[0-9.]+-build\.[0-9]+$/ && $NF>n {n=$NF+0} END {print n+1}')
    if (( next>number )); then number=$next; fi
fi
if [[ -s "$state/reservations.tsv" ]]; then
    last=$(tail -1 "$state/reservations.tsv" | cut -f1)
    if (( last>=number )); then number=$((last+1)); fi
fi
utc=$(date -u +%FT%TZ)
printf '%s\t%s\t%s\t%s\t%s\n' "$number" "$version" "$utc" "$CONFIGURATION" "$revision" >> "$state/reservations.tsv"
zsystem flock -u "$lockfd"

out="$SCRIPT_OUTPUT_FILE_0"
mkdir -p "${out:h}"
cp "$template" "$out"
plutil -replace CFBundleVersion -string "$number" "$out"
plutil -insert FilmDragonRevision -string "$revision" "$out"
plutil -insert FilmDragonBuiltUTC -string "$utc" "$out"
print "$product $version ($number) $revision"
