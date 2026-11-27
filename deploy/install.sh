#!/system/bin/sh
# 免模块部署：把预编译二进制装到 /data/adb/wb2api 并生成启停脚本。
#
# 用法（在本目录下执行）：
#   sh install.sh                  # 默认装到 /data/adb/wb2api
#   sh install.sh /data/local/tmp/wb2api
#
# 前置：本目录（或 dist/）里已有 arm64 的 wb2api、signin、login、credit。
# 已存在的 config.json / auths / data 会被保留，不会覆盖。

set -e

TARGET=${1:-/data/adb/wb2api}
HERE=$(cd "$(dirname "$0")" && pwd)

# 定位二进制：优先本目录，其次 dist/
find_bin() {
    for d in "$HERE" "$HERE/dist"; do
        if [ -f "$d/$1" ]; then
            echo "$d/$1"
            return 0
        fi
    done
    return 1
}

for f in wb2api signin login credit; do
    if ! find_bin "$f" >/dev/null; then
        echo "缺少二进制: $f（请先运行 build-android.sh）" >&2
        exit 1
    fi
done

echo "==> 安装到 $TARGET"
mkdir -p "$TARGET/auths" "$TARGET/data" "$TARGET/logs"

for f in wb2api signin login credit; do
    cp "$(find_bin "$f")" "$TARGET/$f"
    chmod 755 "$TARGET/$f"
    echo "    - $f"
done

cp "$HERE/deploy/wb2api-ctl.sh" "$TARGET/wb2api-ctl.sh" 2>/dev/null || \
    cp "$HERE/wb2api-ctl.sh" "$TARGET/wb2api-ctl.sh"
chmod 755 "$TARGET/wb2api-ctl.sh"
echo "    - wb2api-ctl.sh"

if [ ! -f "$TARGET/config.json" ]; then
    if [ -f "$HERE/config.example.json" ]; then
        cp "$HERE/config.example.json" "$TARGET/config.json"
        chmod 600 "$TARGET/config.json"
        echo "    - config.json（模板，api_key 请自行修改）"
    fi
else
    echo "    - config.json 已存在，保留不动"
fi

echo ""
echo "==> 完成"
echo "    启动: $TARGET/wb2api-ctl.sh start"
echo "    停止: $TARGET/wb2api-ctl.sh stop"
echo "    状态: $TARGET/wb2api-ctl.sh status"
echo "    面板: http://127.0.0.1:7863/panel/"
