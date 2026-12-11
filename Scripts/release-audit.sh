#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The distribution audit (design doc chunk 10.5): builds the Release app, then checks that
#   1. the app's binaries are arm64 only (lipo -archs);
#   2. they link system libraries and frameworks only, and the bundle embeds no other code (otool -L);
#   3. the GPL travels with the source and the app: COPYING in the repository, COPYING and NOTICE in the
#      app's resources, identical to the repository's, and the licence named in the Info.plist;
#   4. no retail data is in the repository (tracked files and new ones git would add) or the app: no pak, progs, map, model, sprite, sound, picture,
#      music, demo or save file (only the small synthetic test fixtures are allowed), no file over 1 MB
#      except the app's own executable, and .gitignore keeps GameData and the game folders out.
# Every failure is printed; the script exits non-zero if any check failed.
#
# Usage: Scripts/release-audit.sh [--app <path to SwiftHeXen2.app>]   (skips the build when given)
set -uo pipefail

root=${0:A:h:h}
cd "$root"
derived_data="$root/build/release-audit/DerivedData"
app=""
if [[ ${1:-} == "--app" && -n ${2:-} ]]; then app=$2; fi

failures=0
pass() { print "  ok    $1" }
fail() { print "  FAIL  $1"; failures=$((failures + 1)) }
step() { print -P "\n%B==> $1%b" }

# Retail data's extensions (pak files, programs, maps, models, sprites, pictures, textures, sounds, music,
# demos, saves) and the folder allowed to hold small synthetic stand-ins for the tests.
retail_pattern='\.(pak|dat|bsp|mdl|spr|lmp|wad|wav|ogg|mp3|mid|gip|dem|sav)$'
fixture_pattern='^(Engine/Tests/[^/]+|AppTests)/Fixtures/'
fixture_limit=65536
size_limit=1048576

step "Source revision"
print "  $(git rev-parse HEAD) ($(git describe --always --dirty))"

if [[ -z $app ]]; then
    step "Release build (arm64)"
    if ! xcodebuild -quiet -project SwiftHeXen2.xcodeproj -scheme SwiftHeXen2 -configuration Release \
        -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived_data" build; then
        print "release-audit.sh: the Release build failed." >&2
        exit 1
    fi
    app="$derived_data/Build/Products/Release/SwiftHeXen2.app"
fi
[[ -d $app ]] || { print "release-audit.sh: no app at $app" >&2; exit 1 }
print "  app: $app"

# Every Mach-O file in the bundle: the executable and anything embedded beside it.
binaries=()
while IFS= read -r -d '' file; do
    if file -b "$file" | grep -q 'Mach-O'; then binaries+=("$file"); fi
done < <(find "$app" -type f -print0)

step "1. Architectures (lipo -archs)"
for binary in $binaries; do
    archs=$(lipo -archs "$binary")
    if [[ $archs == arm64 ]]; then pass "${binary#$app/}: $archs"; else fail "${binary#$app/}: $archs"; fi
done

step "2. Linked libraries (otool -L)"
(( ${#binaries} == 1 )) && pass "one Mach-O file in the bundle: no embedded dylibs or frameworks" \
    || fail "${#binaries} Mach-O files in the bundle: ${binaries[*]#$app/}"
[[ -d $app/Contents/Frameworks ]] && fail "the bundle has a Frameworks folder" || pass "no Frameworks folder"
for binary in $binaries; do
    while IFS= read -r library; do
        case $library in
            /System/Library/*|/usr/lib/*) pass "$library" ;;
            *) fail "non-system library: $library" ;;
        esac
    done < <(otool -L "$binary" | tail -n +2 | awk '{print $1}')
done

step "3. GPL notices and source"
if [[ -f COPYING ]] && head -5 COPYING | grep -q 'GNU GENERAL PUBLIC LICENSE' && grep -q 'Version 2' COPYING; then
    pass "COPYING (GPL version 2) is in the repository"
else
    fail "COPYING with the GPL version 2 is missing from the repository"
fi
for notice in COPYING NOTICE; do
    if cmp -s "$notice" "$app/Contents/Resources/$notice"; then
        pass "the app carries $notice, identical to the repository's"
    else
        fail "the app's Contents/Resources/$notice is missing or differs from the repository's"
    fi
done
grep -q 'https://github.com/Jenavieve-Rose/SwiftHeXen2' NOTICE && pass "NOTICE names where the source is" \
    || fail "NOTICE does not name where the source is"
copyright=$(/usr/libexec/PlistBuddy -c 'Print :NSHumanReadableCopyright' "$app/Contents/Info.plist" 2>/dev/null)
[[ $copyright == *GPL* ]] && pass "Info.plist copyright: $copyright" || fail "Info.plist names no licence"

step "4. No retail data"
retail_tracked=0
while IFS= read -r file; do
    size=$(stat -f %z "$file")
    if [[ $file =~ $fixture_pattern ]] && (( size <= fixture_limit )); then
        pass "synthetic test fixture: $file ($size bytes)"
    else
        fail "retail-like file in the repository: $file ($size bytes)"
        retail_tracked=1
    fi
done < <(git ls-files --cached --others --exclude-standard | grep -iE "$retail_pattern")
(( retail_tracked == 0 )) && pass "no other pak, progs, map, model, sound, picture or music file is tracked"
large=$(git ls-files -z --cached --others --exclude-standard | xargs -0 stat -f '%z %N' | awk -v limit=$size_limit '$1 > limit')
[[ -z $large ]] && pass "no tracked file is over 1 MB" || fail "tracked files over 1 MB: $large"
bundle_retail=$(find "$app" -type f | grep -iE "$retail_pattern")
[[ -z $bundle_retail ]] && pass "no retail-like file in the app" || fail "retail-like files in the app: $bundle_retail"
while IFS= read -r -d '' file; do
    size=$(stat -f %z "$file")
    (( size <= size_limit )) && continue
    if (( ${binaries[(Ie)$file]} )); then
        pass "${file#$app/} is $size bytes: the app's own code"
    else
        fail "${file#$app/} is $size bytes and is not code"
    fi
done < <(find "$app" -type f -print0)
for ignored in GameData/data1/pak0.pak GameData/Portals/pak3.pak data1/pak0.pak portals/progs.dat maps/demo1.bsp; do
    git check-ignore -q --no-index "$ignored" && pass ".gitignore covers $ignored" \
        || fail ".gitignore does not cover $ignored"
done
[[ -z $(git ls-files GameData data1 portals Portals) ]] && pass "no game folder is tracked" \
    || fail "a game folder is tracked"

step "Summary"
if (( failures > 0 )); then
    print "release-audit.sh: $failures check(s) failed."
    exit 1
fi
print "release-audit.sh: all checks passed."
