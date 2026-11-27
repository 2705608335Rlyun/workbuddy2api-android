//go:build !android

package main

// 非 Android 平台沿用系统解析器（/etc/resolv.conf 或系统 API），行为零变化。
func installAndroidResolver() {}
