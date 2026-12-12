# arm64e C/Rust ABI 探针准备结果

日期：2026-12-12。本文记录的是最初本地源准备阶段的状态：当时未推送、未启动 CI、未真实编译或链接，也未装包、录音、请求识别服务或操作设备。后续仓库分支状态以 `BRANCH-CONTENTS.md` 及实际远端回执为准。

## 已完成

- 新目录：`/var/minis/shared/nativevoice-local-20261212/abi-probe-local-20261212/`，与生产插件 `source/` 分离。
- `probe.rs` / `probe.c` 提供 C 调 Rust、Rust 调 C 回调、C 回调重入 Rust，以及 Rust 返回函数指针再由 C 调用的最小场景。没有音频、网络、传输或腾讯服务代码。
- `Cargo.toml` 是独立、无第三方依赖的Rust staticlib探针清单，没有手工伪造Cargo.lock。
- `macho_verify.py` 对常规 ar 静态库对象逐成员核验完整 CPU subtype（包括高位），对最终链接的可执行 Mach-O核验 iOS 平台和最低版本。必须提供经独立基线确认的 `--expected-subtype`；当前值未证实，基线文件故意保持 null。
- `verify_sources.py` 固定四个生产构建相关文件的 SHA，并确认 NativeVoice 原构建硬停仍存在、生产目标未被探针改写；同时约束独立清单无依赖。
- 文档明确区分源码准备、编译链接、设备运行；普通 arm64 不可代替 arm64e，Tier3目标存在不等于有现成 std 或 ABI兼容。

## 实际检查

- `verify_sources.py`：`probe_source_errors=0`，4项生产文件基线匹配。
- `python3 -m unittest discover -s tests -v`：7个**合成 Mach-O / ar 解析器夹具**通过，覆盖正确 arm64e、普通 arm64拒绝、混合完整 subtype拒绝、非iOS平台、部署版本不符、归档平台参数误用拒绝及截断归档。
- 上述测试没有编译或执行任何C/Rust对象。测试用合成字节不能证明Apple工具链产物、真实静态库结构、PAC、链接或iOS运行。

## 保持阻塞

- 没有生成目标 Rust std、项目 Cargo锁、真实 `.a`、iOS可执行文件或包；没有实际探测完整 subtype 数值。
- macOS/Xcode、固定15.5 SDK、Rust源码/stdlib和PAC ABI的具体配对仍未验证；`rustc`在当前环境缺失。没有编译脚本，因为Tier3工具链/stdlib获取路线尚未闭合，避免给出一个看似可跑、实则无证据的命令。
- 只有后续另行批准并确定工具链后，才能在CI/macOS做真实编译/链接；要验证 PAC 运行行为还须另外授权设备验收。
- 生产 `source/build.sh` 的 `exit 3` 硬停、Cargo配置、Makefile、架构声明均未修改。在最初本地源准备阶段，尚未推送、启动 CI、构建、安装或操作设备；之后的分支状态见 `BRANCH-CONTENTS.md`。

明细见同目录 `README.md`、`BASELINE.json` 和 `SHA256SUMS`。
