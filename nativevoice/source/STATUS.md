# NativeVoice 本地候选 0.1.0

## 项目与授权
- 目标：保留 iOS 系统键盘，在备忘录普通文本输入时提供独立语音按钮，按次录音、按次确认向微信协议服务发送音频、定稿只回填原文本光标；不依赖已安装的微信输入法App。
- 本轮获准：仅本地实现与检查。仍未获准：任何真实录音/上传/微信服务请求、iOS构建、CI、推送、安装、设备设置修改、禁注入规则修改、注销或重启。
- 候选源：`source/`，Theos包标识 `com.local.nativevoice`，版本0.1.0，过滤器仅 `com.apple.mobilenotes`；未创建Git提交或远端分支。

## 本地实现
- 已加入仅备忘录的 `UIApplication sendEvent:` 入口、悬浮按钮、系统麦克风声明/授权检查、普通 `UITextView`/`UITextField` 安全输入目标门、失焦/取消/迟到回调 epoch隔离、单次最终插入。针对固定iOS15.5 SDK，17个公开文本/选区入口会先标记当前输入scope失效，后再`%orig`；TextView也观察NSTextStorage编辑通知，不读取文本参数。
- 语音采集采用 AVAudioEngine 候选，限前台、最多60秒，音频类别释放时恢复；结束会先排空已接受tap再送结束帧。系统权限或宿主声明不满足时明确停止，不写TCC/宿主Info.plist。首次系统授权和服务说明不会自动录音；用户还须返回并再次手动点语音。
- 传输源码改自固定 VoiceKey commit `c906e53d0b32c195f87afbd965313f6d3f3b71cb` 的单一微信协议路径，Apache-2.0；新增WSS/Opus静态库接口、单活动会话、有界队列、请求/总时限、取消abort及内存身份。按协议可能发送本次音频、临时设备/会话标识及客户端兼容字段，不读取或上传输入框历史。另保留ISC与Opus BSD许可文件。
- 不再包含模板偏好写入、隐根迁移、面板或未使用配置源码；不恢复已删除的 `minis-keyboard`。

## 检查结果
- 工程doctor：通过；仅确认静态结构、Notes过滤和本地导入。
- `tests/local_static_audit.py`：最新通过0错误；固定iOS15.5 UIKit头文件核验通过，Notes限定的17个公开编辑入口均会标记当前关联scope失效；不依赖不存在的选区通知。
- 纯C `NVGate.h` 宿主 O0/O2：每档16组、997028断言通过；`test_capture_controller_contract.py` 最新26/26源码合同/变体负例通过（含采音排空失败不发送网络finish）；`local_static_audit.py` 与 `doctor.py` 均0错误，构建脚本语法检查通过。
- 完整最终记录：`checks/FINAL-RESULT.txt`、`checks/` 日志与 `SOURCE-SHA256SUMS`。

## 明确阻塞与未验证
- **不是可安装成品。** 未编译Objective-C、Rust、arm64e Mach-O或DEB；未验证链接、签名、真实注入/加载。
- `cargo`/`rustc`不可用，Transport/Cargo.lock缺失；Makefile现有Rust目标是普通`aarch64-apple-ios`，不能推断可链接到RootHide arm64e。官方存在`arm64e-apple-ios` Tier3目标，但本工程尚无与Apple工具链、PAC函数指针、Opus/C依赖及iOS15.5加载相互核对的ABI基线；已记录后续三道验证门，当前不放行。Cargo清单现显式固定候选`rustls=0.23.45`并选`ring`，只处理所审TLS provider缺口的manifest层面；真实resolver/feature树仍未验证。没有安全云构建准备，build.sh故意拒绝继续。
- 输入失焦通过宿主端焦点/目标/选区检查并在固定iOS15.5公开编辑接口前置hook上作废轮次；没有Swift/UIKit真机行为证明。宿主麦克风用途声明、TCC、实际PCM、微信协议接受、准确率/延迟/费用、低内存及取消后已发包处置均未验。

## 本轮未执行
设备/MCP 0；麦克风0；微信握手/注册/识别请求0；iOS构建0；CI/推送/安装0；注销/重启0。没有读取凭据。
