# WorkBuddy2API · Android 原生适配源码（免模块）

[workbuddy2api-panel](https://github.com/misakano7545/workbuddy2api-panel) 的 Android 适配版源码。
**不需要 KernelSU 模块**，编译出 arm64 二进制后放到设备上直接跑。

本仓库只包含免模块的 Android 原生版本。

---

## 本适配改了什么

原包是纯 Go（`go.mod` 声明 `go 1.26.10`，CGO 可关），官方 CI 只出
windows/linux/darwin × amd64/arm64。Android 是 Go 的合法原生目标
（`GOOS=android GOARCH=arm64`），交叉编译即可运行，不需要容器或 Termux 环境。

但直接编译出来会在 Android 上踩两个坑，本适配修掉的就是这两个：

### 1. 时区恒为 UTC（`cmd/server/tz_android.go`）

Android 没有 `/usr/share/zoneinfo`，Go 的 `time.Local` 和 `time.LoadLocation`
全部失效。实测：

```
$ TZ=Asia/Shanghai ./tzprobe   →  UTC 0
$ TZ=CST-8 ./tzprobe           →  UTC 0
```

签到、旅行、保活等排程都按**本地钟点**触发，差 8 小时等于整条调度偏到错误的
时间执行。

修法：
- `import _ "time/tzdata"` 内嵌时区库
- 启动时显式 `time.LoadLocation` 后赋值给 `time.Local`

> 注意：**不能只 import tzdata**。`time` 包的时间初始化早于 `tzdata` 注册，
> 那时加载必然失败并静默退回 UTC，必须在 `main()` 里重新 LoadLocation 一次。

时区来源优先级：`TZ` 环境变量 → `getprop persist.sys.timezone` → `Asia/Shanghai`。

### 2. 域名解析全部失败（`cmd/server/dns_android.go`）

Android 没有 `/etc/resolv.conf`，Go 解析器退回 `[::1]:53`，实测报错：

```
lookup api.github.com on [::1]:53: read udp ...: connection refused
```

项目自带的 `dns_servers` / `WB2A_DNS` 只能兜住上游请求；更新检查、代理池健康探测、
告警 webhook 走默认解析器的路径仍会全灭。

修法：Android 构建下接管 `net.DefaultResolver`，Dial 到显式 DNS
（默认 `223.5.5.5` / `119.29.29.29`，可用 `WB2A_DNS` 覆盖）。

### 3. 挂钩点（`cmd/server/main.go`）

`main()` 开头两行，配套 `tz_other.go` / `dns_other.go` 在非 Android 平台是空实现：

```go
installAndroidResolver()
installAndroidLocalTime()
```

改动全部用 build tag 隔离，**非 Android 平台行为零变化**（已验证 linux/arm64 同样可编译）。

---

## 目录

```
cmd/server/tz_android.go     Android 时区修正（build tag: android）
cmd/server/tz_other.go       非 Android 空实现
cmd/server/dns_android.go    Android DNS 接管（build tag: android）
cmd/server/dns_other.go      非 Android 空实现
cmd/server/main.go           挂钩调用（相对上游的唯一改动）
build-android.sh             交叉编译脚本
deploy/install.sh            一键部署到 /data/adb/wb2api
deploy/wb2api-ctl.sh         start/stop/restart/status
ANDROID-ADAPT.md             适配说明（同本文档）
```

---

## 构建

需要 Go 1.26+：

```bash
./build-android.sh                # 用 PATH 里的 go
./build-android.sh /opt/go/bin/go # 或用指定路径
```

产物在 `dist/`：`wb2api`、`signin`、`login`、`credit`，均为
`GOOS=android GOARCH=arm64 CGO_ENABLED=0` 的静态 ELF。

手动等价命令：

```bash
CGO_ENABLED=0 GOOS=android GOARCH=arm64 \
  go build -trimpath -ldflags="-s -w -X main.appVersion=<ver>" -o wb2api ./cmd/server
```

---

## 部署

```bash
adb push dist/wb2api /data/adb/wb2api/
# 或直接在设备上：
sh deploy/install.sh
```

装完后：

```bash
/data/adb/wb2api/wb2api-ctl.sh start
/data/adb/wb2api/wb2api-ctl.sh stop
/data/adb/wb2api/wb2api-ctl.sh status
```

面板：`http://127.0.0.1:7863/panel/`
`api_key` 在 `/data/adb/wb2api/config.json`（首次启动自动生成随机值）。

### 开机自启（免模块）

KernelSU/Magisk 用户：把下面内容存成 `/data/adb/service.d/wb2api.sh` 并 `chmod 755`：

```sh
#!/system/bin/sh
/data/adb/wb2api/wb2api-ctl.sh start
```

无 root 管理器时，Android 不适合长期驻留后台进程，建议用 Termux 的
`termux-services` 或 `nohup` 手动启动。

---

## 关闭服务为什么曾经失败

这是部署时踩到的真实问题，源码里已修，值得说明：

**根因**：进程用 `./wb2api` 启动，`/proc/<pid>/cmdline` 里只有相对路径。
用 `pkill -f /data/adb/wb2api/wb2api` 这种绝对路径模式**永远匹配不到** —
脚本报「未在运行」，而进程仍然活着并占着 7863 端口。

**修法**（见 `deploy/wb2api-ctl.sh`）：

1. 用 `pidof wb2api` 按**进程名**定位，不依赖路径
2. `SIGTERM` → 轮询等待 10 秒 → 仍未退出则 `SIGKILL`
3. 启动二进制用**绝对路径**，避免 `cd` 之后相对路径基准变化
4. 状态判定只看「进程在不在」+「`/healthz` 通不通」，
   不解析 `netstat`/`ss` 输出（本机 toybox 的 `ss` 输出格式与预期不一致，易误判）

---

## 已验证环境

- 设备：aarch64 / arm64-v8a / Android 17
- Go：1.27.4 交叉编译（源码声明 1.26.10）
- 实测通过：时区为 `Asia/Hong_Kong` (UTC+8)、DNS 解析正常、面板 200、
  启停双向验证、8 轮 start/stop 压测无误报
