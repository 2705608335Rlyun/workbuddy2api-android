#!/usr/bin/env bash
# 构建 Android 原生版二进制（可选，已带预编译产物时不必跑）。
#
# 用法：
#   ./build-android.sh              # 用 PATH 里的 go
#   ./build-android.sh /opt/go/bin/go
#
# 产物：dist/wb2api、dist/signin、dist/login、dist/credit（arm64 静态 ELF）
# 依赖：Go 1.26+。CGO_ENABLED=0 是纯静态，不依赖 NDK，也不用装 Android 工具链。
set -euo pipefail

GO=${1:-go}
command -v "$GO" >/dev/null 2>&1 || { echo "找不到 go: $GO" >&2; exit 1; }

VER=$(date +%Y.%-m.%-d.%-H%M)
OUT=dist

echo "==> $("$GO" version)"
mkdir -p "$OUT"

build() {
    local pkg=$1 name=$2
    echo "    - cmd/$pkg -> $OUT/$name"
    CGO_ENABLED=0 GOOS=android GOARCH=arm64 \
        "$GO" build -trimpath \
        -ldflags="-s -w -X main.appVersion=$VER" \
        -o "$OUT/$name" "./cmd/$pkg"
}

echo "==> 交叉编译 GOOS=android GOARCH=arm64"
build server wb2api
build signin signin
build login  login
build credit credit

echo "==> 完成"
ls -lh "$OUT"
