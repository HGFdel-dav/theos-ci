# DYYY 41.1.34 直播首页 + 联合修复｜单次云编配置

源代码固定提交 `2bf04744d0eb3a02391b05d7050ffae270c461de`（父 fc25d6db），1398条总输入、89个产品文件、3项已批准差异（`DYYYFullscreenCoordinator.m`、`DYYYConstants.h`、`control`）。配置继承 6f8d2962，只新增 `ci/dyyy34` 和独立工作流 `.github/workflows/build-dyyy-joint34.yml`；不修改旧 29/31/32/33 门禁或历史锁。

单次 push 工作流，新分支 `dyyy-deb-41.1.34-live-preview-20261218`；拒绝 attempt!=1，不支持 dispatch，失败停止。使用原成功 macos-15-intel，iPhoneOS15.5 SDK、Theos958fea4、SDK4a48e540、ldid 固定摘要，不在设备/iSH 编 iOS 机器码。

门禁顺序：精确源码与配置身份、75项合成 DEB 测试与5项源码拒绝、工作流协议测试→苹果联合修复+直播预览回归（1713 布局断言/21 真实行为变体、标题25/4真实行为变体、发布10000原值转发与0日志参数、13设置源码反例/10资源源码反例）→29真实 target 及27完整不可变历史→双方案构建→实际 DEB/代码页/符号/dSYM→独立 Linux 复核。苹果原生门缺工具即拒绝，不以 GNU 成功代替。
