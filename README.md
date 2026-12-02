# RideDeck

RideDeck 是一款面向 iPhone 的摩托骑行记录与骑行仪表应用：本机通过 CoreLocation / CoreMotion 记录速度、里程、海拔、姿态与轨迹，并通过 MapKit 展示地图与轨迹回放；同时复用 CarWithin 的 CarPlay 核心，把车机画面、声音和控制回传接入骑行 HUD。

本项目源自 [sageyy/CarWithin](https://github.com/sageyy/CarWithin)，遵循 AGPL-3.0。版权与第三方声明见 `NOTICE.md`、`LICENSE`、`THIRD_PARTY_NOTICES.txt`。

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
- `.github/workflows/ios-build.yml`：macOS runner 上的无签名模拟器编译工作流。

## 地图与数据边界

- 地图**只使用 Apple MapKit**：`RideHUDViewController.swift` 与 `RideDetailViewController.swift` 直接使用 `MKMapView`。项目没有接入第三方地图 SDK，也不需要地图 API Key。
- 骑行数据（位置、速度、里程、海拔、姿态、轨迹、车辆设置）在设备端采集与本地持久化；日志写入本地文件。
- CarPlay 画面、音频、触控与局域网投屏只在本地网络 / 配件链路上传输；代码不上传骑行数据到自建服务器。
- 源码仓库不提交 MFi 证书、私钥或任何用户身份文件。构建工作流会在编译前从 CarWithin 的公开未签名 IPA 中提取其内置身份文件，只注入到本次构建产物里，不写回仓库。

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

> App 入口位于 `RideDeck/AppDelegate.swift`（`@main`），`SceneDelegate` 的 configuration name 与 `Info.plist` 中的 `RideDeck` 一致，根控制器为 `MainTabBarController`。AppIcon 当前是纯色占位图，正式发布前请替换为设计稿图标。

## MFi 身份来源

RideDeck 与 CarWithin 共用同一条配件会话链路，因此复用 CarWithin 公开未签名 IPA 里已经内置的身份文件：

- `certificate.p7b`
- `leaf.cer`
- `private.x963`

`iOS Build` 工作流的第一步 `Stage accessory identity from public CarWithin IPA` 会下载 `CarWithin-1.0.26-unsigned.ipa`，把上述三个文件解压到 `RideDeck/Resources/BundledIdentity/`，再由 `Tools/generate_project.py` 作为 Copy Bundle Resources 打进 App bundle 根目录。安装后 `AccessoryIdentityStore.loadFromBundle()` 直接读取，无需手工导入。

要点：

1. 这些文件被 `.gitignore` 忽略，不会进入源码仓库，也不会出现在 `git status` 里。
2. 只在构建时存在，属于本地产物的一部分；公开分发时请遵守 Apple MFi 相关条款。
3. 若 CarWithin 的版本号变化，需要同步修改工作流中的下载地址。

本地 Mac 构建时，如果希望手工放置身份文件，把三个文件放到 `RideDeck/Resources/` 后运行 `python3 Tools/generate_project.py` 即可，效果与 CI 注入一致。

源码还提供了 `AccessoryIdentityStore.importFromDocuments()`：把同名文件放到 App 的 `Documents/IdentityImport/` 后可导入 Keychain 并清理临时文件。启动时若 Keychain 与 bundle 都没有身份，`AppDelegate` 会尝试调用该接口。该方式适合用 Finder / 文件 App 替换身份的场合。

## 许可

AGPL-3.0。详见 `LICENSE`、`NOTICE.md`、`THIRD_PARTY_NOTICES.txt`、`LICENSES/GPL-3.0.txt` 与 `BigInt-LICENSE.md`。
