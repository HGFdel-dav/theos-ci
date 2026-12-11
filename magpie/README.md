# Magpie 源码存档说明

这个目录集合保存了 Magpie（[mycolor401/magpie](https://github.com/mycolor401/magpie)）的源码，以及配套的 Penguin Go 插件源码。目的是**上游仓库未来不可用时，仍能自行编译和修改**。

保存日期：2026-12-12

## 三个部分

| 位置 | 内容 | 规模 |
|---|---|---|
| `magpie/upstream-source`（分支） | Magpie 完整源码（Go 网关 + iOS 打包层 + 构建流程） | 13,476 文件 / 204MB |
| `magpie/ios-deb/`（主分支目录） | 只和 iOS deb 产物有关的那一层 | 14 文件 / 72KB |
| `magpie/penguin-plugin/`（主分支目录） | Penguin Go 插件源码与说明 | 14 文件 / 60KB |

`magpie/upstream-source` 是**独立分支**，不是主分支的目录，检出方式：

```sh
git clone --branch magpie/upstream-source https://github.com/HGFdel-dav/theos-ci.git
```

## 上游基线

- 仓库：`mycolor401/magpie`
- 分支：`ios-ipa`
- 提交：`7244aaa6ff89eff9dad96425ff001fe7c63f8f09`
- Penguin 插件：`codeXz001/magpie-plugin-penguin-go` 提交 `6780f2020ae94bd14b01bc1b38b15321468c1c48`（v0.1.8）

## 编译/修改前必须知道的四件事

### 1. 没有 Git 历史

存档是**当前状态的快照**，不是完整提交历史——只有一个无父提交。因此：

- 能编译、能改
- **不能** `git log` 追溯作者历史
- **不能**和上游某个旧版本做 `git diff`
- **不能** cherry-pick 上游后续修复

需要历史时，只能重新从上游获取。

### 2. 两个 Google 登录密钥已替换为占位符

`internal/provider/google.go` 里两处：

```
clientSecret: "YOUR_GOOGLE_CLIENT_SECRET_2"   // 原 Antigravity
clientSecret: "YOUR_GOOGLE_CLIENT_SECRET"     // 原 Antigravity 另一组
```

原因：原值是上游硬编码的 Google OAuth client secret，GitHub 的密钥扫描会拦截推送。替换后代码结构未变。

**影响**：Google 账号登录相关功能需要填入自己的 OAuth 凭据才能用；其他功能（本地网关、插件、普通 API Key 供应商）不受影响。

### 3. 编译需要联网抓依赖

源码**不含** `vendor/` 目录，`go.mod` / `go.sum` 在仓库里。编译时 Go 会从公共模块代理下载依赖。

- 上游仓库关闭**不影响**（依赖来自公共代理，不是作者仓库）
- 但编译机必须能访问 `proxy.golang.org`（或配置 `GOPROXY` 镜像）

### 4. iOS deb 不能用手机编

必须 macOS + Xcode 环境。实际路径：

1. 把 `magpie/upstream-source` 分支推到你自己的仓库
2. 用 `.github/workflows/ios-ipa.yml` 在 GitHub Actions 的 macOS runner 上构建
3. 只改维护者脚本时，用 `.github/workflows/repack.yml`（纯 Ubuntu，不排队）

**版本号不是写死的**：`ios/deb/control` 里是 `Version: 1.0-1`，实际发布的 deb 是 `1.0-42`，版本由构建流程注入。要复现 1.0-42 需按当时 workflow 的版本参数执行。

## 未验证事项

- **这份源码没有实际编译过**，能否一次构建成功未经检验。
- 未做安全审计。
- 上游 `main` 分支（非 `ios-ipa`）未存档，如果作者在 `main` 上有更新，这里不含。
- 存档不含发布产物（deb / APK / IPA），deb 可另行从 Releases 获取。

## 授权

Magpie 与 Penguin 插件均为上游第三方代码，各自保留原 `LICENSE`。本仓库中的副本仅作存档，版权归原作者。
