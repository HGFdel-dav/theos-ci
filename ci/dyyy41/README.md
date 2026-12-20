# DYYY 41.1.41 首页直播两路径定向诊断版（修复41.1.40编译）

源码提交 `2fee4123db01b14ff24265e452ec3f67c5a1fee3`，父提交 `818ba32770df0cab2b4e13119068ce5f09907fec`；源码分支 `dyyy-source-41.1.41-preview-path-diag-20261220`。

本配置从 41.1.40 配置父提交 `82942524e9a1af4abeae90a42b86dae22168a9d2` 新增整套 `ci/dyyy41/` 与工作流，目标分支 `dyyy-deb-41.1.41-pin-fix-20261220`。

本版沿用 41.1.41 源提交（已含 41.1.40 ARC 头文件/调用约定修复），并修正配置中遗留的 41.1.40 `DYYY.xm` source pin；首页直播预览两条定向诊断路径、布局和点击逻辑不变。仍需使用 `DYYY_LIVE_PREVIEW_DIAGNOSTICS=1` 编译诊断，并保留普通 `FINALPACKAGE=1`、隐藏符号、日志剥离和双架构打包检查。

云编工作流 `build-dyyy-joint41.yml` 只在 GitHub macOS/Ubuntu runner 执行；本地不安装、不启动应用，也不以本地伪编译代替 Apple 结果。
