#!/system/bin/sh
# 免模块部署的启停控制：start / stop / restart / status
#
# 与 KernelSU 模块版 ctl.sh 同一套逻辑，区别只在于二进制和数据在同一目录，
# 没有 MODDIR，也不写模块描述。
#
# 三个关键点（模块版踩过的坑，这里同样避开）：
#   1. 用 pidof 按进程名定位。不用 pkill -f 匹配绝对路径——进程是用 ./wb2api
#      起的，cmdline 里没有绝对路径，按路径匹配永远失效，会误报「未在运行」
#      而进程仍占着端口。
#   2. 用绝对路径启动二进制，避免 cd 之后相对路径基准变化。
#   3. 状态只看「进程在不在」和「/healthz 通不通」，不解析 netstat/ss 输出
#      （本机 toybox 的 ss 输出格式和预期不一致，容易误判）。

HERE=$(cd "$(dirname "$0")" && pwd)
BIN="$HERE/wb2api"
LOG="$HERE/logs/wb2api.log"
PORT=7863

running_pid() {
    pidof wb2api 2>/dev/null
}

health_code() {
    curl -s -m 3 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/healthz" 2>/dev/null
}

do_start() {
    pid=$(running_pid)
    if [ -n "$pid" ]; then
        echo "已在运行 (pid $pid)"
        return 0
    fi
    if [ ! -x "$BIN" ]; then
        echo "缺少可执行文件: $BIN"
        return 1
    fi
    mkdir -p "$HERE/auths" "$HERE/data" "$HERE/logs"
    cd "$HERE" || { echo "无法进入 $HERE"; return 1; }
    TZ=${TZ:-Asia/Shanghai} setsid nohup "$BIN" -config config.json >>"$LOG" 2>&1 &
    i=0
    while [ $i -lt 40 ]; do
        sleep 0.25
        pid=$(running_pid)
        if [ -n "$pid" ]; then
            echo "已启动 (pid $pid)，面板 http://127.0.0.1:$PORT/panel/"
            return 0
        fi
        i=$((i+1))
    done
    echo "启动失败，日志: $LOG"
    return 1
}

do_stop() {
    pid=$(running_pid)
    if [ -z "$pid" ]; then
        echo "未在运行"
        return 0
    fi
    echo "正在停止 (pid $pid)..."
    kill -TERM $pid 2>/dev/null
    i=0
    while [ $i -lt 40 ]; do
        sleep 0.25
        pid=$(running_pid)
        if [ -z "$pid" ]; then
            break
        fi
        i=$((i+1))
    done
    pid=$(running_pid)
    if [ -n "$pid" ]; then
        echo "优雅退出超时，强制结束 (pid $pid)"
        kill -KILL $pid 2>/dev/null
        sleep 0.5
    fi
    pid=$(running_pid)
    if [ -n "$pid" ]; then
        echo "停止失败，仍存活: $pid"
        return 1
    fi
    echo "已停止"
    return 0
}

do_status() {
    pid=$(running_pid)
    if [ -z "$pid" ]; then
        echo "未运行"
        return 1
    fi
    echo "运行中 (pid $pid)"
    code=$(health_code)
    if [ "$code" = "200" ]; then
        echo "健康检查: HTTP 200，面板 http://127.0.0.1:$PORT/panel/"
    elif [ -n "$code" ]; then
        echo "健康检查: HTTP $code"
    else
        echo "健康检查: 无响应（可能正在启动）"
    fi
    return 0
}

case "$1" in
    start)   do_start ;;
    stop)    do_stop ;;
    restart) do_stop; sleep 1; do_start ;;
    status)  do_status ;;
    *)
        echo "用法: $0 {start|stop|restart|status}"
        exit 2
        ;;
esac
