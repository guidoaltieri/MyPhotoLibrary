#!/bin/bash
# Compila rclone in ios/Rclone/build/Rclone.xcframework (iPhone/iPad e simulatore). Serve un Mac con Xcode e Go.
set -euo pipefail
cd "$(dirname "$0")/../Rclone"
mobile=$(go list -m -f '{{.Version}}' golang.org/x/mobile)
export GOBIN="$PWD/build/bin" PATH="$PWD/build/bin:$PATH"
go install "golang.org/x/mobile/cmd/gomobile@$mobile" "golang.org/x/mobile/cmd/gobind@$mobile"
rm -rf build/Rclone.xcframework
gomobile bind -target=ios/arm64,iossimulator/arm64 -iosversion=17.0 -tags=noselfupdate -trimpath -ldflags="-s -w" -o build/Rclone.xcframework .
du -sh build/Rclone.xcframework
