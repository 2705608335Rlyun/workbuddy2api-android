//go:build !android

package main

// 非 Android 平台由操作系统提供 zoneinfo，沿用系统时区，行为零变化。
func installAndroidLocalTime() {}
