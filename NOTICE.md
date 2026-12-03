# NOTICE（RideDeck）

RideDeck 源自开源项目 [sageyy/CarWithin](https://github.com/sageyy/CarWithin)，是在其 CarPlay 会话、投屏、触控与音频核心之上构建的 iPhone 骑行记录 / 骑行仪表应用。RideDeck 遵循上游的 **AGPL-3.0** 授权条款发布；任何基于本项目的修改与分发都应保留本声明及相应许可证。

## 随仓库保留的许可证与声明

- `LICENSE`：GNU Affero General Public License v3.0 全文。
- `THIRD_PARTY_NOTICES.txt`：上游第三方来源、改编关系与授权说明。
- `LICENSES/GPL-3.0.txt`：GNU General Public License v3.0 全文。
- `BigInt-LICENSE.md`：vendored BigInt 的 MIT 许可证。

上游声明中提到的 PlayPort / DiPlay / xcertplay 适配代码遵循 GPL-3.0-or-later；`Services/CarPlayCore/Vendor/BigInt/` 下的 BigInt 源码遵循 MIT。详细清单请以 `THIRD_PARTY_NOTICES.txt` 为准。

## 从 CarWithin 复制的核心文件与职责

| 路径（相对仓库根目录） | 职责 |
| --- | --- |
| `RideDeck/Services/CarPlayCore/Core/Pairing.swift`、`PairSetup.swift`、`MFiSAP.swift`、`IAP2.swift`、`AccessoryMessages.swift`、`AccessoryIdentity.swift` | MFi / iAP2 认证、配对密钥交换、会话请求与配件消息封包；负责“会话建立”。 |
| `RideDeck/Services/CarPlayCore/Crypto/TDSCarKitCrypto.c`、`Crypto/include/TDSCarKitCrypto.h` | C 侧 AES-CTR 实现，供 MFiSAP 签名加密使用。 |
| `RideDeck/Services/CarPlayCore/NativeReceiver.swift`、`CarPlayMediaSession.swift`、`Core/ScreenStream.swift`、`Core/VideoCodec.swift`、`Core/AnnexB.swift`、`FragmentedMP4.swift`、`H264Surface.swift` | CarPlay RTSP 事件通道、视频流解帧、H.264/H.265 解码与画面渲染；负责“画面接收”。 |
| `RideDeck/Services/CarPlayCore/Core/AudioStream.swift`、`CarPlayAudio.swift`、`BackgroundKeepAlive.swift` | RTP 音频接收、AAC/PCM/Opus 播放、麦克风回传与后台音频保活；负责“声音接收”和 Wi-Fi 伴音链路。 |
| `RideDeck/Services/CarPlayCore/H264Surface.swift`、`CarPlayInfo.swift`、`CarPlayMediaSession.swift`、`CarPlayControls.swift` | 触摸坐标转 HID 报告、旋钮/主页/音量等控制键回传；负责“触控回传”。 |
| `RideDeck/Services/CarPlayCore/SameDeviceProbe.swift`、`VideoOutputServer.swift`、`BrowserReceiverPage.swift`、`DirectAccessoryTransport.m/.h` | 同机探测、局域网服务发现、浏览器投屏页与直连传输；负责“局域网投屏”。 |
| `RideDeck/Services/CarPlayCore/SettingsUI.swift`、`HTTPSConfiguration.swift`、`LocalTLSIdentity.swift`、`AccessoryIdentityStore.swift` | 设置页下拉控件、HTTPS/本地 TLS 与 MFi 身份读写。 |
| `RideDeck/Services/CarPlayCore/DiagnosticLog.swift`、`RideDeck/ViewControllers/LogViewController.swift` | 会话日志、异常退出报告与日志查看界面。 |

## 适配说明

`NativeReceiver.swift` 与 `ReceiverConfiguration.swift` 从上游复制后做了裁剪：删除车机/仪表输出分支、BMS 与手把按键等与骑行无关的逻辑，仅保留本机 CarPlay 会话、局域网投屏、Wi-Fi 伴音与触控回传。私有接口调用（CoreAccessories/iAP2）、HID 描述符、协议字节布局与原文件一致，未作改写。

## MFi 身份说明

源码仓库**不包含** Apple MFi 身份文件，也不提交任何配件证书或私钥。以下文件被 `.gitignore` 忽略：

- `certificate.p7b`
- `leaf.cer`
- `private.x963`

CarWithin 的公开未签名 IPA 中已经内置了这三份身份文件。「iOS 在线编译」工作流仅在分支调试构建时从该 IPA 提取它们到 `RideDeck/Resources/BundledIdentity/`，随构建产物打进 App bundle，因此本仓库的未签名构建包可以建立 CarPlay 会话，而源码仓库本身始终保持干净。

这些文件仅用于本地侧载与调试构建，不包含于 GitHub Release 的 IPA。本项目不对 Apple 认证资格、证书来源合法性或再分发作任何声明；公开分发产物前请自行确认符合 Apple MFi 相关条款。

导入方式与替换方式见 `README.md`。
