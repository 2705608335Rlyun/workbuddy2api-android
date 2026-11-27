//go:build android

package main

// Android 没有 /etc/resolv.conf，Go 的 net 包解析器会退到 [::1]:53，
// 于是进程内所有域名解析直接失败（"lookup xxx on [::1]:53: connection refused"）。
// 面板/网关自己可以靠 config.dns_servers 兜住上游请求，但更新检查、健康探测、
// 告警 webhook 等走默认解析器的路径仍会全灭，所以在 Android 上直接接管
// net.DefaultResolver，给一份可用解析器列表（可用 WB2A_DNS 覆盖）。
import (
	"context"
	"net"
	"os"
	"strings"
	"time"
)

// androidFallbackDNS 默认解析器：阿里 + 腾讯，两个都不可达时才报错。
var androidFallbackDNS = []string{"223.5.5.5:53", "119.29.29.29:53"}

func installAndroidResolver() {
	servers := androidFallbackDNS
	if v := strings.TrimSpace(os.Getenv("WB2A_DNS")); v != "" {
		var list []string
		for _, s := range strings.Split(v, ",") {
			s = strings.TrimSpace(s)
			if s == "" {
				continue
			}
			if !strings.Contains(s, ":") {
				s += ":53"
			}
			list = append(list, s)
		}
		if len(list) > 0 {
			servers = list
		}
	}
	net.DefaultResolver = &net.Resolver{
		PreferGo: true,
		Dial: func(ctx context.Context, network, _ string) (net.Conn, error) {
			// Android 上 UDP 到公网解析器是通的；逐个试，全失败才返回错误。
			var lastErr error
			for _, srv := range servers {
				d := net.Dialer{Timeout: 5 * time.Second}
				conn, err := d.DialContext(ctx, "udp", srv)
				if err == nil {
					return conn, nil
				}
				lastErr = err
			}
			return nil, lastErr
		},
	}
}
