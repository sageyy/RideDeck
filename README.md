# RideDeck

RideDeck 是一款面向 iPhone 的摩托骑行记录与骑行仪表应用：本机通过 CoreLocation / CoreMotion 记录速度、里程、海拔、姿态与轨迹，并通过 MapKit 展示地图与轨迹回放；同时复用 CarWithin 的 CarPlay 核心，把车机画面、声音和控制回传接入骑行 HUD。

本项目源自 [sageyy/CarWithin](https://github.com/sageyy/CarWithin)，遵循 AGPL-3.0。版权与第三方声明见 `NOTICE.md`、`LICENSE`、`THIRD_PARTY_NOTICES.txt`。

## 下载

从 [GitHub Releases](https://github.com/sageyy/RideDeck/releases/latest) 下载公开的未签名 IPA 和 SHA-256 校验值。需要自行签名后安装。公开版本不内置 MFi 身份；CarPlay 用户可按下文说明导入有权使用的配件身份。

## 模块结构

- `RideDeck/Models/`：数据模型与 Core Data 持久化。
- `RideDeck/Services/`：`Telemetry.swift`、`RideRecorder.swift`、`VehicleStore.swift`、`DeviceServices.swift` 等应用层服务，以及 `CarPlayService.swift` 对底层 CarPlay 核心的封装。
- `RideDeck/Services/CarPlayCore/`：从 CarWithin 复制的会话、投屏、音频、触控、协议与诊断代码。
  - `Core/`：iAP2 / MFiSAP / 配对、RTSP、画面与音频流、HID、二进制工具。
  - `Crypto/`：C 侧 AES-CTR 实现与头文件。
  - `Vendor/BigInt/`：vendored BigInt（MIT）。
- `RideDeck/ViewControllers/`：首页、骑行 HUD、记录、详情、车辆管理、设置、日志等界面。
- `RideDeck/Views/`：自绘图表、车辆剪影与 UIKit 辅助视图。
- `RideDeck/Resources/`：资源目录、`Assets.xcassets`、本地化字符串 `Localizable.xcstrings` 与 Core Data 模型 `RideDeck.xcdatamodeld`。
- `Tools/generate_project.py`：无第三方依赖的 Xcode 工程生成脚本。
- `.github/workflows/ios-build.yml`：macOS runner 上的无签名真机编译工作流。

## 地图与数据边界

- 地图**只使用 Apple MapKit**：`RideHUDViewController.swift` 与 `RideDetailViewController.swift` 直接使用 `MKMapView`。项目没有接入第三方地图 SDK，也不需要地图 API Key。
- 骑行数据（位置、速度、里程、海拔、姿态、轨迹、车辆设置）在设备端采集与本地持久化；日志写入本地文件。
- CarPlay 画面、音频、触控与局域网投屏只在本地网络 / 配件链路上传输；代码不上传骑行数据到自建服务器。
- 源码仓库不提交 MFi 证书、私钥或任何用户身份文件。分支调试构建会注入配件身份文件，不写回仓库；公开 Release 的标签构建不注入。

## 倾角、轨迹与车辆输出

- 爱车页会自动采集第一个稳定姿态作为零点，无须手动校准即可显示「参考倾角」。换支架方向后，骑行前重新校准可获得更准确的左右倾角。
- 起骑校准：停车固定手机、扶正车身，点「确认直立」后保持约 2 秒；再只向左倾并保持约 2.5 秒，无须右倾。校准后可以看实时数值，扶正确认接近 0°，再点开始。也可以跳过。
- 骑行默认显示跟随定位的地图与实时轨迹。切换到 CarPlay 时，画面替换地图作为背景，HUD 数据和轨迹记录继续运行；切回地图就能看到刚刚记录的路线。「地图显示实时轨迹」只影响显示。MapKit 底图需要系统能访问地图服务或已有缓存。
- 在「车辆管理 → 选中车辆 → 投屏输出设置」可编辑该车的输出方式、仪表地址、分辨率、声音等；「设置 → 当前车辆的输出设置」是快捷入口。旧版全局输出设置仅迁移到升级时的当前车辆，其他车辆可各自配置。HTTPS 证书与域名是应用级共享配置。

## 骑行恢复、线路分享与车辆手账

- 骑行中约每 10 秒写本机草稿，暂停、切后台和打点也会保存。重启后可继续、保存已记录部分或丢弃；恢复、暂停和 GPS 中断处按分段显示，不跨断点累计里程。
- HUD 左下角可切换「离线轨迹」，地图加载报错时会自动切换。只显示 GPS 位置和已记录线路，不下载地图、不提供转向导航。隐藏实时轨迹只影响显示。
- 支持手把映射的车辆可将按键设为「标记骑行地点」。也可停车后在 HUD 控制球里点「标记地点」。定位信号不足时不使用过时位置。
- 「记录 → 骑行详情」支持拖动位置进度条、查看估计停留与编辑标记。导出 GPX 或线路图时可隐藏起终点 500 米内的轨迹点；GPX 为 WGS84，不附带标记、车名或采样时间。「去这里」只把选中位置交给导航 App，不保证沿原线行驶。
- 线路图片使用苹果地图快照与实际轨迹，显示全程里程、用时、最高/平均车速、倾角、G 值、爬升、下降和最高海拔。底图需要时会联网加载，加载失败可选无底图示意图。旧记录的下降量按连续轨迹海拔估算，新记录随爬升一起累计，暂停和 GPS 断点不跨段计算。
- 「车辆管理 → 编辑车辆 → 保养与补能」按车记录仪表里程、机油、胎压、加油或充电。换油里程由手册和人工录入决定；App 已记录里程单独显示。

## CarPlay 接入与移植范围

- 先在 iOS「设置 → Wi-Fi」连仪表热点，仪表停留在「手机互联」。打开 RideDeck，选择车辆后点**一键启动**。车辆页可保存独立的 SSID、信道、开放网络选项及蓝牙绑定；手把学习不是启动的前提。系统 Wi-Fi / 蓝牙连上，只表示传输可用，CarPlay 卡片收到关键帧后才显示「已连接」。
- 在「车辆管理 → 编辑车辆」选择品牌和型号，再在「投屏输出设置」选择按车辆自动识别、浏览器、仅本机或 AirPlay。自动识别使用已保存的车型或仪表预设；九号、极核未指定型号时回退到浏览器，不猜仪表规格。见[车型资料与兼容范围](docs/vehicle-projection-models.md)。iPad 可开启接收模式，发送端在同网段发现接收端。
- 保留 RideDeck 的首页、HUD、记录和车辆管理，接入了 CarWithin 的浏览器自适应、音频路由、画中画、仪表手把输入、ANT BMS 卡片（手机及兼容的九号仪表）和版本历史 / 手动检查更新。自动加入 Wi-Fi 需要侧载签名保留相应权限；iOS 后台不允许 App 主动加入时，由系统自动加入，或手动进系统 Wi-Fi。回到正确网络后应用再续连。
- 版本检查使用 RideDeck 的 GitHub Releases，不会把 CarWithin 的 IPA 当成更新。若没有公开 Release，测试包在 Actions 的 `ridedeck-build`。维护者可用 `python Tools/make_ios_update.py <ipa> --notes <notes.txt> --output ios-update.json` 生成发布元数据。
- 本仓库不替换为上游整套 UI，也不复制原项目的支付二维码。鸣谢、支持及反馈入口链接到原项目。新增输出对照表和真机复测步骤见 [CarPlay 移植说明](docs/carplay-port.md)。

## Windows 开发 + GitHub Actions 构建

Windows 上无法运行 `xcodebuild`，因此推荐“Windows 编辑源码、GitHub macOS runner 编译”的流程：

1. 在 Windows 上 clone 仓库，用 VS Code 等编辑器修改 Swift / Objective-C / C / 资源文件。
2. 新增、删除或重命名源文件后，在项目根目录执行：

   ```bat
   python Tools/generate_project.py
   ```

   脚本只使用 Python 标准库，会重新生成 `RideDeck.xcodeproj/project.pbxproj` 与共享 scheme `RideDeck.xcscheme`，输出稳定。
3. 提交源码及需要保留的工程文件。不要提交 `certificate.p7b`、`leaf.cer`、`private.x963` 等身份文件。
4. 推送到 `main` 或 `master`，或在 Actions 页面手动运行 **iOS Build**。
5. 工作流会 checkout、从 CarWithin 公开 IPA 提取配件身份、使用 runner 默认 Xcode、生成工程，然后执行：

   ```bash
   xcodebuild -project RideDeck.xcodeproj -scheme RideDeck \
     -configuration Release -sdk iphoneos \
     CODE_SIGNING_ALLOWED=NO \
     -derivedDataPath build/source
   ```

   构建成功后会打包 `RideDeck-unsigned.ipa`。编译日志 `build.log` 与 IPA 都会通过 artifact 上传；工作流不需要钥匙串或签名证书。使用 `-sdk iphoneos` 是为了避开部分 macOS runner 上模拟器 runtime 与 Xcode SDK 版本不匹配的问题（与 CarWithin 的构建方式一致）。
6. 如需在 Mac 本地构建，同样先运行 `python3 Tools/generate_project.py`，再打开 `RideDeck.xcodeproj`，或执行上面的 `xcodebuild` 命令。

> App 入口位于 `RideDeck/AppDelegate.swift`（`@main`），`SceneDelegate` 的 configuration name 与 `Info.plist` 中的 `RideDeck` 一致，根控制器为 `MainTabBarController`。

## MFi 身份来源

RideDeck 与 CarWithin 共用同一条配件会话链路，因此复用 CarWithin 公开未签名 IPA 里已经内置的身份文件：

- `certificate.p7b`
- `leaf.cer`
- `private.x963`

「iOS 在线编译」工作流仅在分支调试构建时下载 `CarWithin-1.0.26-unsigned.ipa`，把上述三个文件解压到 `RideDeck/Resources/BundledIdentity/`，再由 `Tools/generate_project.py` 作为 Copy Bundle Resources 打进 App bundle 根目录。安装后 `AccessoryIdentityStore.loadFromBundle()` 直接读取，无需手工导入。

要点：

1. 这些文件被 `.gitignore` 忽略，不会进入源码仓库，也不会出现在 `git status` 里。
2. 这些文件仅用于调试构建。公开 Release 跳过身份注入，并在上传 IPA 之前检查包内不含这三个文件。
3. 若 CarWithin 的版本号变化，需要同步修改工作流中的下载地址。

本地 Mac 构建时，如果希望手工放置身份文件，把三个文件放到 `RideDeck/Resources/` 后运行 `python3 Tools/generate_project.py` 即可，效果与 CI 注入一致。

源码还提供了 `AccessoryIdentityStore.importFromDocuments()`：把同名文件放到 App 的 `Documents/IdentityImport/` 后可导入 Keychain 并清理临时文件。启动时若 Keychain 与 bundle 都没有身份，`AppDelegate` 会尝试调用该接口。该方式适合用 Finder / 文件 App 替换身份的场合。

## 许可

AGPL-3.0。详见 `LICENSE`、`NOTICE.md`、`THIRD_PARTY_NOTICES.txt`、`LICENSES/GPL-3.0.txt` 与 `BigInt-LICENSE.md`。
