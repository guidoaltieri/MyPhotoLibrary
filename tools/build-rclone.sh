#!/usr/bin/env bash
# Compila rclone per Android dentro app/src/main/jniLibs (da lì Android permette di eseguirlo).
# Servono Go e l'NDK (ANDROID_NDK_LATEST_HOME, ANDROID_NDK_HOME o $ANDROID_HOME/ndk/*).
set -euo pipefail
cd "$(dirname "$0")/rclone"
NDK="${ANDROID_NDK_LATEST_HOME:-${ANDROID_NDK_HOME:-$(ls -d "${ANDROID_HOME:?}"/ndk/* | sort -V | tail -1)}}"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
OUT=../../app/src/main/jniLibs
for abi in ${@:-arm64-v8a x86_64}; do
  case $abi in
    arm64-v8a) arch=arm64 cc=aarch64-linux-android29-clang ;;
    x86_64) arch=amd64 cc=x86_64-linux-android29-clang ;;
    *) echo "ABI sconosciuta: $abi" >&2; exit 1 ;;
  esac
  mkdir -p "$OUT/$abi"
  # cgo serve per i nomi di rete: senza, su Android Go non trova il server DNS.
  # 16384: pagine di memoria da 16 KB dei telefoni più recenti
  CGO_ENABLED=1 GOOS=android GOARCH=$arch CC="$BIN/$cc" \
    go build -trimpath -ldflags "-s -w -extldflags=-Wl,-z,max-page-size=16384" -o "$OUT/$abi/librclone.so" .
  ls -la "$OUT/$abi/librclone.so"
done
