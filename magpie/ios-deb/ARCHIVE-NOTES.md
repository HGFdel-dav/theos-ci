# Magpie iOS（越狱 deb）打包源码

## 来源与授权

- 上游项目：<https://github.com/mycolor401/magpie>（分支 `ios-ipa`）
- 上游提交：`7244aaa6ff89eff9dad96425ff001fe7c63f8f09`
- 许可证：见同目录 `LICENSE`（原文保留）
- 取回日期：2026-12-12

**这是上游第三方代码的存档副本，用于离线留存与查阅，不是我们原创。** 上游更新请以作者仓库为准。

## 这份是什么

不是 Magpie 的完整源码树（那部分有 331MB，含 Go 网关主体 `internal/`、站点 `site/` 等），而是**只和 iOS deb 产物有关的那一小块**：

```
ios/deb/control          deb 元数据（包名 ai.usemagpie.app / 版本 / 架构 iphoneos-arm64e）
ios/deb/postinst         安装后脚本：ldid 签名、写动态 wrapper、生成 launchd daemon、uicache
ios/deb/prerm            卸载前脚本：bootout daemon、删 plist 与 wrapper
ios/host/main.m          App 外壳（WKWebView 容器）
ios/host/Info.plist      App 的 Info.plist
ios/bun-shim/bunshim.c   让 Bun 在 iOS 上跑起来的 shim
ios/bun-shim/*.py        Mach-O 依赖改写辅助脚本
ios/RELEASE_NOTES.md     上游的 iOS 发布说明
workflows/ios-ipa.yml    出 deb 的构建流程
workflows/repack.yml     仅改脚本时重打包的流程
```

**注意**：这里只有「打包 ios deb 的那一层」。真正干活的网关程序 `/usr/bin/magpie` 是用 Go 写的，源码在完整仓库的 `internal/` 与 `main.go` 里，共约 331MB，不在本目录。要能独立重建这个 deb，还需要那份完整源码。

## 装出来的包结构

| 路径 | 作用 |
|---|---|
| `/Applications/magpie.app` | 前端，全屏 WKWebView |
| `/usr/bin/magpie` | 网关本体（Go 二进制） |
| `/usr/bin/magpie-bun` | 插件运行时 Bun |
| `/usr/bin/bunshim.dylib` | 补 Bun 依赖的 macOS 专有符号 |
| launchd `ai.usemagpie.gateway` | 后端常驻，崩溃自动拉起 |

端口：面板 `127.0.0.1:3430`，网关 `127.0.0.1:3425`（OpenAI 兼容，Key 填 `magpie`）。

## 构建说明

由 `workflows/ios-ipa.yml` 在 macOS runner 上产出；只改维护者脚本时由 `repack.yml` 在 Ubuntu 上重打包，不占 macOS 队列。

## 版本差异

上游 `ios/deb/control` 里写的是 `Version: 1.0-1`，实际发布的 deb 是 `1.0-42`——版本号由构建流程注入，不是写死在 control 里的。若要复现 1.0-42，需按当时 workflow 的版本参数执行。

## 未验证

- 未在本机重建过该 deb（iOS 二进制需在 macOS + Theos/iOS SDK 环境编译）。
- 未做安全审计。
