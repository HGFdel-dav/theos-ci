# DYYY 41.1.36 直播首页局部父边界修复

产品以干净41.1.34为父，仅父容器有限坐标/裁剪或页面边界检查、版本常量、包版本共3路径变化。保留32节点上限，不含41.1.35诊断。源码固定 `7399135ea74ebd4f8679d7f1849f55f5895b5913`，本次仅修正主机测试的目录别名比较并新增真实单层/双层软链接回归，父提交 `6e2d944b3ec9e276dc52059a634ab64e76361df0`。新分支绑定 `dyyy-deb-41.1.36-host-path-alias-20261219`。生产依赖准备器、工具锁定、原有测试与构建流程不变，原失败运行50450426385保留，不重跑。旧34与历史29/27配置、产品提交和全部布局/验包测试不改。

## 固定主机打包工具

原运行50433893461失败于 `brew install dpkg`，没有到产品编译。替代流程放在独立GitHub步骤，使用 `host-tools.lock.json` 固定的官方Homebrew Intel Sonoma预编译包（macOS最低14.0），不运行brew、不源码编译、不修改Homebrew共享目录：

- 公式固定提交：[44d2d53a83b639038c1806cc50f3b5cef2c5ac4a](https://github.com/Homebrew/homebrew-core/tree/44d2d53a83b639038c1806cc50f3b5cef2c5ac4a)。该提交公开的dpkg1.23.7、libmd1.2.0、xz5.8.3、gettext1.0 bottle均按完整SHA下载并校验。仅提取dpkg-deb和其所需的3个动态库，再按文件SHA、x86_64、macOS版本和完整依赖链复核。Mac工具不改字节、不补丁、不重新签名。
- 存放在 `RUNNER_TEMP/dyyy36-host-tools`，Python启动器只为dpkg-deb及其子进程设置隔离库目录，不把DYLD设置导出给全部任务。机制见 [Apple dyld手册](https://github.com/apple-oss-distributions/dyld/blob/main/doc/man/man1/dyld.1) 的 DYLD_LIBRARY_PATH 按库文件名优先搜索规则。
- 该dpkg-deb内的GNU tar调用路径固定为 `/usr/local/opt/gnu-tar/bin/gtar`。失败日志显示已有gnu-tar1.35，[对应runner镜像工具清单](https://github.com/actions/runner-images/blob/macos-15/20261215.0925/images/macos/toolsets/toolset-15.json)也列出GNU tar。运行时仍核对实际来源路径、版本并记录SHA；缺少或版本不符直接失败，不升级、不删除锁目录、不创建兼容软链。
- 工具真运行时，先审计3库确从私有目录加载，再用微型主机DEB测试版本、字段、控制/载荷解压、包信息、内容列表、控制目录提取。全部成功且证据写完才向 `GITHUB_PATH` 发布启动器目录，后续步骤继续原来所有测试。失败先保存阶段/原因并停止。
- SHA校验、归档和参数传递可在Linux离线检查；Mac二进制未在本地运行，动态加载和解包可用性仍需单独批准的下一轮Mac云编验证。本地模拟不能写成真实Mac成功。网络取包仍可能失败，但不会再退回不受控Homebrew安装。


沿用Apple Foundation/ARC布局1713项、21运行反例、设置13/资源10源码反例、标题25及4反例、正式版10000次转发检查；完整29及27历史、SDK15.5双scheme构建、签名/隐藏符号/dSYM、Linux独立验包。单次新分支push，attempt1；失败收证停止，不dispatch或重跑。安装与真机显示和点击另验。不裁剪不等于越界可点击，不承诺真机修好。
