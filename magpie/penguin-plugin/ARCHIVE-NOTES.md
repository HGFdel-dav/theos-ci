# magpie-plugin-penguin-go（存档副本）

## 来源与授权

- 上游项目：<https://github.com/codeXz001/magpie-plugin-penguin-go>
- 作者：codeXz001
- 许可证：MIT（原文保留在同目录 `LICENSE`）
- 本目录内容的固定版本：`6780f2020ae94bd14b01bc1b38b15321468c1c48`（package version `0.1.8`）
- 取回日期：2026-12-12

**这份是第三方代码的存档副本，不是我们原创。** 保留原始 `LICENSE` 与作者署名；改动若发生，另见下方「已知问题」与 `patches/`（如有）。上游更新时以作者仓库为准。

## 这是什么

Magpie / Agent2API 的脚本插件，把 Penguin Go（`https://go.penguin.ooo`）的 MMSP 协议转成 OpenAI Chat Completions 协议，让只支持 OpenAI 格式的客户端能通过 Magpie 网关使用 Penguin 的模型。

插件在 Magpie 里通过 Bun 运行时加载，安装后表现为一个名为 `Penguin Go` 的供应商。

## 文件清单

```
package.json           插件元数据（name / version / magpie 段）
index.mjs              插件入口：config / auth / provider 钩子
lib/api.mjs            Penguin 面板与 MMSP 协议封装
lib/mmsp.mjs           请求与响应的协议互转（核心）
lib/browser.mjs        浏览器登录支持
lib/mailpool.mjs       邮箱池建号支持
lib/qying-auth.mjs     登录与续期
icon.svg               图标
test/*.test.mjs        上游自带测试（node --test）
SHA256SUMS.txt         上述文件在本副本中的校验值
```

## 安装（设备上）

Magpie 面板 → 插件 → 安装 → 填 GitHub 地址：

```
github:codeXz001/magpie-plugin-penguin-go
```

指定固定版本可写成：

```
github:codeXz001/magpie-plugin-penguin-go#6780f2020ae94bd14b01bc1b38b15321468c1c48
```

账号接入有两种方式：
- **API Key（仅对话）**：粘贴 `ep_...`。不查余额、不签到，也不会自动建号。
- **Cookie / 浏览器登录**：能查余额与签到，但会自动创建或复用 `ep_` 密钥，且可能触达活动奖励逻辑。按需选用。

## 已知问题（实测，2026-12-12，Magpie iOS 1.0-42）

在 iOS 上通过 Magpie 网关使用时的实测结论，供后续排查参考：

1. **`temperature` 会触发 HTTP 400。** `lib/mmsp.mjs` 会把 `body.temperature` 原样塞进 MMSP 的 `config.temperature`，Penguin 侧不接受，返回 400 `InvalidRequestError`。
   验证方式：同样消息去掉 `temperature` 即 200；`top_p`、`top_k`、`presence_penalty`、`frequency_penalty` 均可通过。
2. **内嵌图片（data: base64）会触发 400。** 只有 `http(s)://` 形式的图片地址可用；`data:image/...;base64,...` 一律被拒。实测同一模型给 `https://…/python.png` 能正确描述内容。
   影响：手机端截图/相册图都是内嵌形式，而 Minis 发图固定使用 `data:`，因此带图的对话必然失败。
3. **部分模型不可用。** `gemini-4-hydrogen`、`gemini-omni-1.2-flash` 在站点侧返回 502 或长时间无响应；`gemini-3.5-flash`、`gemini-3.8-flash`、`gemini-4-argon` 正常。
4. **模型列表分页字段不规范。** 网关 `/v1/models` 在 `has_more: false` 的同时仍返回 `last_id`，客户端若按「有 last_id 就继续翻页」实现，会重复请求同一页并报 `Model list pagination looped`。这与插件无关，是 Magpie 网关与客户端翻页判断的组合问题；绕开方式是手动登记模型条目。

上述 1、2 两点可通过对 `lib/mmsp.mjs` 打补丁规避（去掉 temperature 透传、把非 http 图片降级为文字提示），但补丁会在插件升级时被覆盖，故本存档保留**上游原始文件**，补丁不混入正文。

## 未验证 / 边界

- 未验证 Magpie 官方是否支持该插件的全部能力（余额、签到、自动续期）。
- 未验证 iOS 之外平台的表现。
- 本目录仅为源码存档，未做安全审计；插件会接触账号密钥，使用前请自行评估。
