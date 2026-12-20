# DYYY 41.1.42 被动承载层与命中取证诊断版

预计算源码提交 `add8d9c2fc35abd905acb461d04b4fdb130b1642`，父提交 `2fee4123db01b14ff24265e452ec3f67c5a1fee3`；源码分支 `dyyy-source-41.1.42-carrier-evidence-diag-20261221`。

本配置从 41.1.41 已验证配置父提交 `5e6a60faf395ee8daf211efbb5545580dcd6984d` 新增整套 `ci/dyyy42/` 与工作流，目标分支 `dyyy-deb-41.1.42-carrier-evidence-diag-20261221`。

本版在 41.1.41 定向预览路径诊断基础上，仅在 `DYYY_LIVE_PREVIEW_DIAGNOSTICS=1` 开启时新增被动、限量取证：
- 触发 32 节点上限时记录该根最多 256 节点 / 18 层完整子树及到 `page` 祖先链；
- 限量记录当前预览页触碰开始事件祖先链与 `UIControl` 动作；
- 在 `HTSEventForwardingView`、`IESLiveLayoutContainerView`、`IESLiveStackView` 的 `hitTest:withEvent:` 调用 `%orig` 后被动记录原结果，绝不改动返回值或任何布局/点击行为。

非诊断编译全部为零行为占位；保留 `FINALPACKAGE=1`、隐藏符号、日志剥离、`iPhoneOS15.5.sdk` 和双架构打包核验。

云编工作流 `build-dyyy-joint42.yml` 只在 GitHub macOS/Ubuntu runner 执行；本地不安装、不启动应用，也不以本地语法检查代替 Apple 结果。
