//go:build android

package main

// Android 上没有 /usr/share/zoneinfo，也没有 TZif 文件可读：
// time.Local 恒为 UTC（实测 TZ=Asia/Shanghai 与 TZ=CST-8 均无效）。
// 签到/旅行/保活等排程按本地钟点触发，差 8 小时即整条调度偏到错误时间。
// 内嵌 tzdata 让 LoadLocation 可用（时间初始化顺序见 installAndroidLocalTime）。
import (
	"log"
	"os"
	"os/exec"
	"strings"
	"time"
	_ "time/tzdata"
)

// androidLocalTimeZone 依次取 TZ 环境变量、Android 系统属性，最后回落上海。
func androidLocalTimeZone() string {
	if v := strings.TrimSpace(os.Getenv("TZ")); v != "" {
		return v
	}
	// persist.sys.timezone 是用户选择的时区（如 Asia/Hong_Kong）。
	if out, err := exec.Command("getprop", "persist.sys.timezone").Output(); err == nil {
		if v := strings.TrimSpace(string(out)); v != "" {
			return v
		}
	}
	return "Asia/Shanghai"
}

// installAndroidLocalTime 显式把 time.Local 指到真实时区。
// 不能只靠 TZ 环境变量：time 包的时间初始化早于 time/tzdata 的注册，
// 那时加载必然失败并静默落回 UTC，所以这里用 LoadLocation 重新载一次。
func installAndroidLocalTime() {
	name := androidLocalTimeZone()
	loc, err := time.LoadLocation(name)
	if err != nil {
		log.Printf("[tz] 时区 %q 加载失败（%v），回落 Asia/Shanghai", name, err)
		loc, err = time.LoadLocation("Asia/Shanghai")
		if err != nil {
			log.Printf("[tz] 内嵌 tzdata 异常，继续使用 UTC：%v", err)
			return
		}
	}
	time.Local = loc
	log.Printf("[tz] 本地时区已设为 %s（%s）", name, time.Now().Format("2006-01-02 15:04:05 MST"))
}
