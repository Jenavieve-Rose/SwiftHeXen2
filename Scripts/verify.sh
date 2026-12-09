#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The phase gate's one command: lint, check the Xcode project is current, build Debug and
# Release for arm64, then run every package test and the app tests. Any failure stops the
# script with a non-zero exit status.
#
# Retail-data tests run when SWIFTHEXEN2_DATA is set, or GameData/data1 (or plain data1) with
# pak0.pak sits beside the project; otherwise they are skipped. Parked tests (design doc section 10)
# are skipped too. The summary reports the count either way.
set -euo pipefail

root=${0:A:h:h}
cd "$root"
build_root="$root/build/verify"
derived_data="$build_root/DerivedData"
destination='platform=macOS,arch=arm64'
mkdir -p "$build_root"

step() { print -P "\n%B==> $1%b" }

step "Lint (swift-format --strict)"
swift format lint --strict --recursive Engine App AppTests

step "Xcode project matches project.yml"
# XcodeGen writes paths relative to the project, so regenerate in place against a saved copy.
committed="$build_root/committed-project"
rm -rf "$committed" && cp -R SwiftHeXen2.xcodeproj "$committed"
xcodegen generate --quiet --spec project.yml
if ! diff -r -q "$committed" SwiftHeXen2.xcodeproj -x xcuserdata -x project.xcworkspace; then
    rm -rf SwiftHeXen2.xcodeproj && mv "$committed" SwiftHeXen2.xcodeproj
    print "SwiftHeXen2.xcodeproj is stale: run 'xcodegen generate' and commit the result." >&2
    exit 1
fi

for configuration in debug release; do
    step "Engine package build ($configuration, arm64)"
    swift build --package-path Engine --configuration "$configuration" --arch arm64 \
        --scratch-path "$build_root/swiftpm-$configuration"
done

for configuration in Debug Release; do
    step "App build ($configuration, arm64)"
    xcodebuild -quiet -project SwiftHeXen2.xcodeproj -scheme SwiftHeXen2 -configuration "$configuration" \
        -destination "$destination" -derivedDataPath "$derived_data" build
done

# The live-switch test records a GPU capture; Metal allows that outside Xcode only with this set.
export MTL_CAPTURE_ENABLED=1

step "Engine package tests"
package_log="$build_root/package-tests.log"
swift test --package-path Engine --scratch-path "$build_root/swiftpm-debug" 2>&1 | tee "$package_log"

step "App and package tests through the SwiftHeXen2 scheme"
rm -rf "$build_root/app-tests.xcresult"
xcodebuild -quiet -project SwiftHeXen2.xcodeproj -scheme SwiftHeXen2 -destination "$destination" \
    -derivedDataPath "$derived_data" -resultBundlePath "$build_root/app-tests.xcresult" test

step "Summary"
grep -E 'Test run with' "$package_log" || true
print "Skipped package tests: $(grep -c ' skipped' "$package_log" || true)"
print "verify.sh: all steps passed."
