# DYYY 41.1.40 首页直播两路径定向诊断版

源码提交 `818ba32770df0cab2b4e13119068ce5f09907fec`，父提交 `597ff6b599595aea839da67483315ab4a026ba8f`；源码分支 `dyyy-source-41.1.40-preview-path-diag-20261220`。

本配置从 41.1.39 配置父提交 `ea3e12488d39b1cf40a5b785f8c294486ee432fb` 新增整套 `ci/dyyy40/` 与工作流，目标分支 `dyyy-deb-41.1.40-preview-path-diag-20261220`。

改动只用于首页同一直播预览的两条诊断路径：自动进房提示出现、标准 UIKit 控件/触摸事件、提示消失或重排，以及无提示时的周期快照；不改变布局、点击、自动进房或发布加固。仍使用 `DYYY_LIVE_PREVIEW_DIAGNOSTICS=1` 编译诊断，并保留普通 `FINALPACKAGE=1`、隐藏符号、日志剥离和双架构打包检查。

云编工作流 `build-dyyy-joint40.yml` 只在 GitHub macOS/Ubuntu runner 执行；本地不安装、不启动应用，也不以本地伪编译代替 Apple 结果。
