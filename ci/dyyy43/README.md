# DYYY 41.1.43 诊断留存可靠性构建配置

仅供已获批准后的一次 GitHub 构建。本次以首次 41.1.43 源码 f0f846a0 为父，只改一份存储测试：第八组在写完内容后重新设置 04600 并读回断言，再执行原拒绝写入和保留全部旧记录的检查；不改布局、原生命中返回值或零高安全门。源码身份/父/精确输入清单见BINDING与SOURCE-TREE。

- 固定HGFdel-dav/theos-ci；只允许新配置分支push触发一次、attempt=1；不新增手动触发、安装或设备步骤。
- 继续使用macos-15-intel、固定iPhoneOS15.5.sdk和现有工具锁；历史29/27回归及旧diagnostic声明负例保留，旧ci/dyyy42/及其原始失败夹具不改。
- 编包前新增carrier/run.py严格门禁：真实Apple clang在macOS执行同一生产C存储器/注错用例、生产策略53断言、6个运行期拒绝变异、28协议/范围测试、5个真实保存到新进程重组测试；普通用户所有权用例允许明确报告2个skip，同一二进制另在受控root临时夹具执行且必须0skip，不把跳过报通过。
- 宿主测试宏开启Darwin扩展声明；两条原测试的内层clang入口由只在本runner生效的适配器改为使用同一经验证Apple clang + macOS SDK + feature宏，不改被冻结的store测试；runner核验这两个原测试文件SHA前后相同和实际编译命令。纯协议mock测试不输出“Apple原生通过”标识。
- 测试镜像复制在独立scratch并用-B禁字节码，防止改变冻结源码。只在唯一受控root-fixtures目录清理提权测试文件；四条用户/owner × production/fault存储日志均重新解析，并核对断言下限、跳过数、预期孤儿数、日志SHA和JSON摘要一致。
- 同一门禁另外用固定15.5SDK对真实Trace文件双架构×诊断/发布做语法检查、对Store.c双架构检查。**macOS文件IO执行、iOS目标语法、Theos编包、真UIKit与真机分别报告。** 本门禁不运行UIKit helper、不证明设备触碰效果。
- build.sh必须先通过carrier协议、实际门禁和精确source_commit回执校验，再进入双scheme make package；任何失败或NOTRUN都不编包。
- 43验包源输入精确97个DYYY产品文件（93+4），身份清单1413项/相对首次43仅变更 store_tests.c，97项产品输入均不变；原包装/签名/载荷/符号/dSYM独立核验规则保留。

本地仅准备接线，不执行云编。Apple原生测试、完整App加载与真机日志留存仍需后续分段授权验证。成品仍是诊断版，不是遮挡修复版。
