#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-BuildTextAnnotations/Build/Products/Debug/Paper.app}"
output="$(mktemp -d /tmp/Paper-sandbox-math.XXXXXX)"
probe="$output/MathProbe.app"
ditto "$app" "$probe"
plutil -replace CFBundleIdentifier -string com.Paper.SandboxedMathRendererProbe "$probe/Contents/Info.plist"
plutil -replace CFBundleName -string MathProbe "$probe/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string MathProbe "$probe/Contents/Info.plist"
xcrun swiftc -swift-version 5 -default-isolation MainActor -parse-as-library \
    Paper/MathFormulaRenderer.swift Tests/SandboxedMathRendererProbe.swift \
    -o "$probe/Contents/MacOS/Paper"
codesign -d --xml --entitlements "$output/entitlements.plist" "$app"
plutil -lint "$output/entitlements.plist"
codesign --force --sign - --entitlements "$output/entitlements.plist" "$probe"
codesign --verify --strict "$probe"
open -n -g -W --stdout "$output/stdout.log" --stderr "$output/stderr.log" "$probe"
sed -n '1,40p' "$output/stdout.log"
if ! rg -q '^PASS: sandboxed app rendered' "$output/stdout.log"; then
    sed -n '1,40p' "$output/stderr.log"
    printf 'FAIL: signed sandbox probe. Logs: %s\n' "$output"
    exit 1
fi
printf 'PASS: production app entitlements and bundled resources. Logs: %s\n' "$output"
