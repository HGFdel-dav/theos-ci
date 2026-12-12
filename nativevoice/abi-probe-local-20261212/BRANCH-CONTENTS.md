# 分支内容与触发范围

仓库：`HGFdel-dav/theos-ci`
分支：`nativevoice-arm64e-probe-20261212`
基于当时核实的 `main`：`acfc1329a8a7aed4e006eae51d4b8ca51eb57ddc`。

该分支仅放置独立 NativeVoice C/Rust ABI 探针、离线 Mach-O 检查器、合成解析器测试及四个生产构建控制文件的只读基线副本。没有产品源代码、deb/dylib、编译产物或 GitHub Actions workflow 文件。

推送新分支不会匹配现有打包任务：`build-theos.yml` 只匹配 `debs/**` 或该 workflow 本身；其它相关插件任务也只匹配其专属产品路径或手动 `workflow_dispatch`。本分支不触及这些路径。此结论仅说明 push 路径过滤，不等于已经启动或完成任何 CI。

离线检查：`verify_sources.py` 通过；7 个合成 Mach-O/ar 测试通过；SHA256SUMS 覆盖本分支目录文件。没有调用 Rust/C 编译器、没有真实 Mach-O、没有生成包或执行程序，也没有设备、录音、网络/ASR请求。

该分支用于专用后续实验准备；它不包含可执行 CI workflow。macOS CI workflow 的添加/dispatch 及工具链实验仍须单独完成并遵守 `probe-ci-preparation/toolchain-review.md` 的硬停条件，包括完整 SDK 下载物可信 SHA256 未闭合时不得启动实验。
