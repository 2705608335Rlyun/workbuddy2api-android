# workbuddy2api-panel Android 适配说明

原包是 Go 源码（go.mod 声明 go 1.26.10，纯 Go，CGO 可关），官方 CI 只出
windows/linux/darwin × amd64/arm64。本设备 aarch64（arm64-v8a，Android 17），
本身就是原生 GOOS=android 的合法目标，交叉编译即可运行，无需容器。

## 改动（3 处，全部用 build tag 隔离，非 Android 行为零变化）

1. `cmd/server/tz_android.go`（新增）
   Android 没有 /usr/share/zoneinfo，实测 `TZ=Asia/Shanghai`、`TZ=CST-8` 全部无效，
   `time.Now().Zone()` 恒为 `UTC +0`。签到/旅行/保活排程按本地钟点触发，差 8 小时
   等于整条调度落在错误时间。修法：`import _ "time/tzdata"` 内嵌时区库 +
   显式 `time.LoadLocation` 后赋值 `time.Local`。
   注意不能只靠内嵌 tzdata：time 包的时间初始化早于 tzdata 注册，那时加载必然失败
   并静默落回 UTC，必须启动时再 LoadLocation 一次。
   时区来源顺序：`TZ` 环境变量 → `getprop persist.sys.timezone` → `Asia/Shanghai`。

2. `cmd/server/dns_android.go`（新增）
   Android 没有 /etc/resolv.conf，Go 解析器退回 `[::1]:53`，进程内所有域名解析
   直接失败（实测 `lookup api.github.com on [::1]:53: connection refused`）。
   项目自带 `dns_servers` / `WB2A_DNS` 只能兜住上游请求，更新检查、代理池健康探测、
   告警 webhook 走默认解析器的路径仍会全灭。修法：Android 构建下替换
   `net.DefaultResolver` 的 Dial 到显式 DNS（默认 223.5.5.5 / 119.29.29.29，
   可用 `WB2A_DNS` 覆盖）。

3. `cmd/server/main.go`
   在 `main()` 开头调用上述两个安装函数。配套 `tz_other.go`、`dns_other.go`
   在非 Android 上是空实现。

## 构建

```sh
CGO_ENABLED=0 GOOS=android GOARCH=arm64 \
  go build -trimpath -ldflags="-s -w -X main.appVersion=<ver>" -o wb2api ./cmd/server
```

已验证 linux/arm64 同时可编，说明改动没破坏原平台。

## 目录（/data/adb/wb2api）

    wb2api        主程序
    signin login credit   配套工具（同架构）
    config.json   配置（api_key / dns_servers 已调整）
    auths/        账号目录（热重载，每 10s 扫一次）
    data/         运行状态、日志归档
    logs/wb2api.log
    start.sh      前台启动
    run-bg.sh     后台常驻（nohup，已在跑）
    stop.sh       停止

## 使用

```sh
cd /data/adb/wb2api
./run-bg.sh          # 后台启动
./stop.sh            # 停止
```

面板 http://127.0.0.1:7863/panel/ ，API Key 在 config.json 的 api_key。
面板需要 `Authorization: Bearer <api_key>`，页面本身(200)可直接打开。
