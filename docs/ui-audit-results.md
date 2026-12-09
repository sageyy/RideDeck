# RideDeck UI 补齐结果与验收索引

改前逐控件表见 [ui-audit.md](ui-audit.md)（基线 `9ff43be`）。下表用相同编号对应实际实现。「已接入」指代码可追踪，不指已经看过 iPhone 界面。未改的按钮、分割线、弹窗和媒体例外可沿改前表定位；没有添加截图中假设的功能。

## 逐号处理结果

| 审计项 | 实际改动 / 结果 |
|---|---|
| H01–H03 | `HomeViewController` 保留标题、原图标和状态回调。窄宽或辅助字体可重排标题；紧窄大字号可让两枚胶囊纵排。状态使用 `.inset/.positive/.selection`，仍按原状态取色并更新 VoiceOver 值。 |
| H04–H08 | 车辆卡沿用 `rd_card`；车型可换行；原切换按钮用 `rd_style(.secondary)`；图片高度由安全宽度估算、等比容器不变；水印在材质与内容之间、不参与字号放大。 |
| H09–H11 | 三块今日统计共用 `.inset` 和等宽数值，大字号一列。最高时速、最大倾角、总里程与单位仍是原字段。 |
| H12–H15 | 实时速度、倾角、G 值、海拔用原图标/值，在 4/2/1 列之间切换。不改读数更新条件和格式。 |
| H16–H19 | 投屏标题/状态可纵排；地图图标、虚线、原就绪提示和 CARPLAY ACTIVE 保留。占位 `.inset`、连接时黑色 `.media`、原动作按钮用共用主样式，保持其三种文本/图标。 |
| H20–H22 | 天气标签可换行，来源按钮共用样式；最近骑行标题/指标适配并保留缩略地图，地图缺失徽标用实底；主 scroll 安全区与 dock 残余。 |
| R01–R04 | 记录标题/工具条用 backdrop，管理、全选、删除分别是共用的轻/次/危险按钮。管理模式空间不足时标题与动作分行，无独立筛选器。 |
| R05–R10 | 日期可换行；等宽里程/分钟/倾角按 3/1 列重排；沿用轻量 `.row` 卡片和 12pt 行间距，不添加分线。空态语义字号、原图标；末项走共用 inset。R09 无此控件。 |
| D01–D05 | 返回和分享使用同一圆形按钮及 VoiceOver 名称，标题用可扩张头部；日期正文和包括秒的原时间格式保留。 |
| D06–D10 | MapKit 保持原标记、轨迹、摄像机、高德外链。右边工具条复用 `.inset`，保留控制、逻辑及 1px 分隔，倾角说明共用 inset。 |
| D11–D16 | 原生 UISlider 保留跟踪回调与 thumb，仅上下轨道主题色、最小热区；原提示可换行，时间线与去这里是次/主按钮；原车型和里程字段，大数字是 56pt 等宽基准。 |
| D17–D21 | 图表只换外围字级与倾角 inset，绘图保持；返回列表、分享线路、删除分别使用次/主/危险样式。主滚动有实际 dock 补偿；全屏图容器仍受独立 safeArea 保护。 |
| D22–D23 | 时间线继承新列表/安全区。未改分享海报、系统导航选单、地图标注或线路导出。 |
| S01、M14、T01、T07 | 内嵌表格下沿改到宿主 safeArea；可见滚动范围依据真实 dock 上沿，扣掉系统已给的 `adjustedContentInset.bottom - contentInset.bottom`。表格另加 16pt 尾距，指示器同步。不是给所有屏幕写固定 dock 高度。 |
| S02–S16、S18、S20 | 原生分组标题/说明、Switch、disclosure 均留存，复用行底、分隔和可换行文本配置；组内项目及显隐见对应编号。 |
| S17、S19、S21–S24 | 下拉/文本输入一行不够即上下排，继续使用原 UIMenu/UITextField 和已存值，不重建正在输入的字段。车辆列表名使用语义字级，保养及补能走原列表/弹窗。 |
| S25–S28 | 实际引用共享分段容器/选中块、皮肤卡/徽标/按钮、选项与字段外观；预览的黑色属于信号画布。可用皮肤、状态、时钟字段、最大速度及原配置回调均未改。 |
| S29–S34 | 遥测编辑器按钮、菜单和安全区；BMS 实时参数格、预览外角和重排行尾距；HTTPS 输入沿用共用样式。实时读数、拖动缩放、扫描、证书和帧率设置保持。 |
| S35–S39 | MFi 原生选取保留；关于和日志用共享卡面、标题/等宽字；版本页原 `NavigationStack` 加视口安全补偿、下载样式共用配色；全屏 CarPlay 只改工具按钮和状态字。 |
| M01–M05 | 品牌主卡实际使用 `rd_card`，自带卡面时外层不再重复画 row 卡。保留汽车图标、RideDeck、版本和三项汇总，文字可换行。 |
| M06–M14 | 应用信息、我的数据、支持开发和更多，包括应用名称／版本、车辆数量／骑行次数／总里程、咖啡、车辆、关于、日志，沿用 native list 分组；支付宝、二维码和保存回调不动。 |
| F01–F06 | 返回、标题、速度/倾角/G、地图与 CarPlay 切换按钮采用 `GlassDesign.Focus`。头部避开横屏禁区；窄宽四项可分两行，实时数字与单位适度放大（为同屏可读上限分别 40pt/19pt）。 |
| F07–F12 | 保持全屏地图和视频渲染；离线背景/海拔/离线按钮/菜单/Toast 统一深色实底。菜单内容在短高屏可独立滚动，Toast 多行且仍按原时间隐藏。地图触控、视频、记录和状态计算不改。 |
| L01–L04 | 遮罩正常 62% 黑，辅助开关任一开启时不透明；弹窗用 `.focusCard`（iOS 26 Liquid Glass / 旧系统深色系统模糊 / 辅助实底），标题/副标题依动态字号。 |
| L05–L10 | 四个安装方向保留原文字、图、选取方法。共用深色内嵌格和两像素选中描边、实底、`.selected` trait，说明可换行。 |
| L11–L15 | 自定义校准/返回、开始骑行/确认、跳过用共用按钮；必要时纵排。进度环、阶段牌、错误保留；短屏仍走弹窗自己的 scroll，不继承底栏。 |
| T02–T06 | 五项和原图标不改。46pt 橙圆与「骑行」保持同一按钮，至少 44pt 目标高度，caption 可两行；系统 Tab 仍是导航容器。 |
| T08、C14–C17 | 原生 Alert、actionSheet、文件/照片/分享 Sheet 交由系统绘制：保持原 preferredStyle、role、anchor、内容及生命周期。不用 KVC 篡改，也不宣称和自定义表面逐像素一致。 |
| C01 | 原生 UINavigationController/SwiftUI NavigationStack/toolbar 保留。UIKit `standardAppearance`，iOS 26 `scrollEdge/compact` 走系统；旧版 `backgroundEffect`、`shadowColor`、`titleTextAttributes`；辅助实底 `configureWithOpaqueBackground`。 |
| C02–C04 | `GlassSurfaceView` 是唯一 UIKit 效果视图创建处。`GlassCard` 是 SwiftUI 入口，复用 token 与同等级降级策略；`rd_style`、`rd_useFont` / UIFontMetrics 和 `rd_styleBadge` 在实际页面调用，不新增目标/动作。 |
| C05–C10 | UITableView 的原生组头页脚/列表指示器保留，行的两级颜色/多行配置；UISwitch/AVRoutePickerView 仍 native；UISlider 只调轨道和 hit height；字段、segment、ChoiceMenu 见相应编号。 |
| C11–C13、C18 | 系统 ProgressView 只调 tint；校准环和 Toast 用专属 token；各空态/错误/加载不改状态机。地图、图表、实时仪表、QR、外部分享图等内容不是装饰卡片，不改渲染或数据。 |

## 实际修改文件（不含保留的渲染／业务文件）

- `RideDeck/Theme/`: `GlassCard.swift`, `GlassDesign.swift`, `GlassSurface.swift`。
- `RideDeck/Views/`: `UIKitHelpers.swift`, `RideTabDock.swift`, `LeanCalibrationView.swift`, `RideRouteMap.swift`。
- `RideDeck/ViewControllers/`: `MainTabBarController.swift`, `HomeViewController.swift`, `RecordsViewController.swift`, `RideDetailViewController.swift`, `SettingsViewController.swift`, `MineViewController.swift`, `RideHUDViewController.swift`, `VehicleManagementViewController.swift`, `TelemetryLayoutViewController.swift`, `AboutViewController.swift`, `LogViewController.swift`, `RDCarPlayDisplayViewController.swift`。
- `RideDeck/Services/CarPlayCore/`: `SettingsUI.swift`, `BMSCardOrderViewController.swift`, `BMSCardPreviewView.swift`, `BMSLiveSummaryView.swift`。这些是界面文件；`ANTBMSController.swift`、仪表协议、H264 视频、解码、输出 renderer 未改。
- `RideDeck/Services/Releases/AppReleaseViews.swift`：仅 `View` 和 `ButtonStyle`。下载、验证、落盘未改。
- `.github/workflows/ios-build.yml`（Xcode 26.3 与 iOS 16 包检查不变）、`Tools/GlassDesignSmoke.swift`、`Tools/UIAuditSmoke.py`、本文和 `docs/ui-audit.md`。

## 复查方式与剩余风险

1. `python Tools/UIAuditSmoke.py`：检查已知 Liquid Glass API 守卫、单一 UIKit 模糊实现、各页组件接入、scroll/table/SwiftUI dock 路径、SDK 与部署目标；不是 UIKit 运行时测试。
2. `GlassDesignSmoke`：测试实底对比度、辅助功能材质选择、四列/两列/单列断点、无 dock/已避让/部分覆盖/横屏小数点/非零 contentOffset 的 inset 算术。由 macOS CI 编译运行。对比度测试不适用于实际半透明/强光。
3. GitHub `iOS 在线编译`：跑完整回归与 Release IPA 打包。最低目标 `16.0` 和 `DTSDKName=iphoneos26.*` 是包检查。Runner 路径更换、SDK API 类型检查、自动化检查规则，是可能的 CI 失败原因，不等于逻辑或真机结果。
4. 原生标题/Sheet、动态大字、嵌套表与键盘、地图法务信息、iPad 分屏及短高横屏需要实际布局验证。Windows 环境未采集截图；未报告真机耗电、内存和视觉验证结论。

## 不安装也能核对的验收清单

- [ ] 对照上述 ID，在 GitHub 文件视图搜 `rd_style`、`rd_applyCardStyle`、`rd_useFont`、`rd_reserveDock` 和 `GlassTabHostingController`，确认是在控件所在文件调用，而非只写工具类。
- [ ] 横向核对 H01–H22 / R01–R10 / D01–D23 / S01–S39 / M01–M14 / F01–F12 / L01–L15 / T01–T08 的文本、图标、原入口与行为例外。没有筛选器、内嵌高德 SDK、无操作的分享圆钮或空切换格是源码事实，不是本次删减。
- [ ] 搜 `glassEffect`、`UIGlassEffect` 和 `UIVisualEffectView`：前两者只在两个主题封装的 iOS 26 guard 内；后者只有一个创建地；两个辅助开关均能选择 `.solid`。
- [ ] 设置→末行、我的→日志及 BMS 字段顺序：在源码看到 safe-bottom、实际 viewport 与 dock 上沿、扣除系统 inset、16pt 滚尾和指示器；普通 scroll 无重复 16pt，弹窗/全屏各自独立。
- [ ] GitHub Actions：对应提交的材质/接入检查、Swift 布局算术、旧功能回归、Release archive 和未签名产物通过。核对包中的 iOS 16.0 与 iOS 26 SDK，而非只看 Xcode 大版本。
- [ ] 待有设备再看：浅深色＋两种辅助开关＋最大字号、横屏安全区、地图锚点与右侧按钮、快速切 Tab、键盘 Pinyin 输入、VoiceOver、锁屏记录、草稿恢复、CarPlay 重连和输出质量。此项不计为 CI 验收。
