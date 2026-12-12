# 分支内容与触发范围

仓库：`HGFdel-dav/theos-ci`
分支：`nativevoice-arm64e-probe-20261212`
基于当时核实的 `main`：`acfc1329a8a7aed4e006eae51d4b8ca51eb57ddc`。

该分支包含独立 NativeVoice C/Rust ABI 探针、离线 Mach-O 检查器、合成解析器测试、依赖路径审计脚本、四个生产构建控制文件的只读基线副本，以及一个仅对此分支/探针路径触发的 macOS GitHub Actions workflow。它不会运行 Theos 或插件包构建任务，不含产品源码、deb 或 dylib。

workflow 固定 SDK Git commit 和完整 SDK 目录 Git tree ID，并校验选择的 SDK 文件 SHA；Rust nightly 组件来源由固定官方日期 manifest 和每个压缩包 SHA 校验。完整 SDK tar 归档 SHA-256 未知且未声称已核验；实验使用不可变 Git 内容身份作为来源固定方式。实际 ABI subtype 未有可信预批准值，workflow 只把同次 Xcode 输出的 C 对象和 Rust 产物作实验一致性比较。

推送初始源分支时尚未包含 workflow，故当时未触发构建。新 workflow 的提交推送会触发本分支探针任务。离线源测试 9/9 夹具通过；实际 GitHub run 状态与编译/链接结果须以后续远端回执为准。设备 PAC、安装、音频/ASR、生产插件构建均不在任务内。
