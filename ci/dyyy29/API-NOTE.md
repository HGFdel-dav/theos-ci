# DYYY29 验包器合成测试与 API 边界说明

## 本次范围与实测结果

- 只新增本目录 `test_verify_deb.py`、`API-NOTE.md`，另按授权输出 `../../../config-checks/deb-unit.log`（相对本目录，即 `push29/config-checks/deb-unit.log`）。未修改验包器、真实源码或真实清单。
- 仅读取相邻 `verify_deb.py`，未扫描工程、未读取隐藏会话或环境变量值；无推送、CI、设备、MCP、iOS 编译或安装。
- 实测：Python 3.12.16，宿主 `/usr/bin/dpkg-deb`；**75 个 unittest 测试方法全部通过，0 failure、0 error、0 skip**，耗时 **224.318 秒**。参数组合使用 `subTest`，不另计为测试方法。
- 验包器执行前后 SHA-256 均为 `45ce7bc0d7fc68122b1b62f18feb5215f0e0f93a99cf73ab9ddcfda6f8610923`；本轮未改动其内容。
- 验包器文本读取器显示 413 行，`wc -l` 为 412，原因是末行没有换行；不是本轮增删行。

## 运行

在本目录运行（只用 Python 标准库；需要已有的 `dpkg-deb`）：

```sh
python3 -B test_verify_deb.py > ../../../config-checks/deb-unit.log 2>&1
```

测试 runner 显式向 stdout 输出。启动时禁用字节码写入；临时源树、清单、解析器、占位 dylib、DEB、输出目录全部由 `TemporaryDirectory` 创建并清理。测试直接运行时缺少 `dpkg-deb` 会非零退出，不静默跳过集成路径。

## 固定 CLI 与 API 约定

```text
--deb PATH --scheme rootless|roothide --source SOURCE/debs/DYYY
--built-dylib PATH --output OUT [--dsym PATH] [--collect]
```

- `verify(deb, scheme, source, built_dylib)` 返回 `(report, dylib_bytes, filter_bytes)`，不写入输入。
- `verify_source(source)` 返回 `(binding, legacy_parser_module)`；清单须恰有 88 个 `debs/DYYY/` 输入，每个文件绑定哈希、大小和 mode，并绑定两份 legacy parser。仅顶层真实 `.theos/`、`packages/` 目录被排除，其目录本身若为链接仍拒绝。
- `safe_name` 拒绝绝对路径、任何 `..` 分量、反斜杠和控制字符；它会规范化 `./`、重复斜杠。tar 层在规范化后拒绝重名；source manifest 层要求原路径本就规范化且不是 `.`。
- `ar_members` 检查三成员顺序、严格内嵌 `debian-binary == b"2.0\n"`、大小、截断、奇数长度填充和重复。压缩名称测试仅验证名称白名单，不声称实际解压所有压缩格式。
- `tar_members` 硬拒绝非数字 `uid=0,gid=0`；`uname/gname` 仅为记录字段，不能覆盖数字属主。拒绝链接、设备、FIFO、稀疏成员、危险或重复路径、额外非零尾部、非允许权限。目录须 0755 且大小为零；普通文件在 parser 层只允许 0644/0755，再由 verify 层区分具体文件权限。
- `rootless` 的 payload 位于 `var/jb/Library/MobileSubstrate/DynamicLibraries/`；`roothide` 位于 `Library/MobileSubstrate/DynamicLibraries/`。两者都恰有 `DYYY.dylib` 和 `DYYY.plist`，目录集合也精确匹配，不接受任意额外文件或缺失目录。
- control 只有 `control` 文件，可有根目录 `.`；所有维护脚本/额外元数据硬拒绝。包名/版本固定 `com.huami.dyyy` / `41.1.29`；架构分别为 `iphoneos-arm64` / `iphoneos-arm64e`。
- `output_path` 返回解析后的输出路径但不创建它；输出不得是链接、非空目录或文件，也不得落在 source 所属仓库内。旧 PASS 不会被新检查冒充覆盖；失败也不表示会删除已有旧结果。
- 默认只写 `PACKAGE-VERIFY.json` 与 `SHA256SUMS`；`--collect` 额外复制 DEB、dylib、plist，并在发布前重新检查 DEB 哈希与输出目录。失败不发布新 PASS，临时 staging 被清理。

## 合成隔离与不能据此宣称的能力

**本测试不生成 iOS 机器码，也不验证机器码、Mach-O 或签名。**

1. 构造 88 个临时源文件（control、plist、86 个文本占位文件）和两份临时 legacy parser，并生成对应临时清单。真实 source/manifest 不被打开或修改。
2. 只在测试上下文中将 `MANIFEST_PATH` 指向临时清单、将 `FILTER_SHA256` 指向合成 plist 的哈希。生产固定哈希的值另由 `test_fixed_contract` 断言。合成通过不证明真实 88 输入与真实固定 plist 已被重新验过。
3. `verify_source`、`load_legacy`、AR/TAR 校验、`verify`、CLI 和实际 `dpkg-deb` 解包流程保留执行。临时 legacy TAR/fields adapter 是测试替身，不是对项目原始两份 legacy parser 的回归覆盖。
4. 临时 `verify_dual` 仅识别以 `DYYY29 TEST ONLY -- NOT MACH-O` 开头的 JSON 数据，返回合成 slices；由真实 `verify` 检查安装名、最低系统版本、entitlements 和依赖目标策略。占位 dylib 连 Mach-O 头都没有。
5. 两个正常 scheme 使用真实 AR/未压缩 TAR 合成 DEB，由宿主 `dpkg-deb` 解包；未调用编译器、xcrun、dwarfdump 或设备。
6. `MAX_TAR`、`MAX_DEB` 个别测试临时降低上限验证越界分支，不声称进行了 64 MiB/16 MiB 压力测试。所有 mock 都限于测试内存并自动恢复。

## 75 项测试分组

| 类别 | 方法数 | 覆盖 |
|---|---:|---|
| SafeNameTests | 4 | 固定版本/88输入/固定filter哈希、规范化、穿越与控制字符、重复JSON键 |
| ArTests | 7 | 压缩名称组合、末尾斜杠、坏头/大小、截断/填充、内嵌版本、重复/额外/顺序 |
| TarTests | 12 | 正常文件与目录、穿越、规范化重复、链接/设备/稀疏、0:0、权限、根文件、目录大小、大小对齐、128成员边界、尾部、parser不一致、PAX有效路径/属主 |
| UuidTests | 5 | 双架构UUID、大小写/空行、同UUID不同架构、重复/数量、畸形输出、parser局部边界 |
| OutputPathTests | 6 | 缺失/空目录、仓库内拒绝、文件/旧PASS、链接/悬空链接、链接父目录、解析路径与相似前缀 |
| SourceTests | 17 | 88输入绑定、只读导入与模块恢复、生成目录例外、路径/链接/FIFO、源码哈希/大小/mode、缺失/额外、清单版本/数量/重复键/非规范路径、filter锚点、legacy哈希/条目 |
| VerifyTests | 16 | 正常两scheme、先验源码/AR拒绝、control/payload非root、各文件权限、包/版本/架构、源control、元数据/Installed-Size、维护脚本、payload精确集合/目录、plist语义、built不一致、JSON镜像策略 |
| CliOutputTests | 8 | 必填CLI、报告/收集、hash与mode、失败不发布、旧PASS拒绝、无效dSYM原子失败、验后DEB变化、保留文件名冲突 |

## 确切失败、风险与未验证项

- **本轮测试失败：无。** 没有 expectedFailure，也没有通过跳过掩盖失败。
- 已证实的局部边界：`uuid_pairs` 只要求两个不同的 `(arch, UUID)` 元组，因此接受两个不同 UUID 都标为 arm64。该行为以显式 characterization 测试保留，不当作完整双架构 dSYM 已通过。源码中的 `collect_dsym` 后续仍与 image slices 的完整集合精确比较；本轮未执行真实 dwarfdump/dSYM 正常打包流程，不能据此给出 dSYM 真品验证结论。
- 真实 legacy Mach-O/TAR/fields parser、机器码、双架构真实性、代码签名、真实源清单绑定、完整压缩格式解压、资源极限压力、TOCTOU/恶意并发换目录，不属于本轮证明范围。
- 无 CI/安装/加载/注入/运行功能/功耗/温度验证；测试中的合成 `PASS` 不能作为可安装包或真机可用证据。
