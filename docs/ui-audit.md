# RideDeck 逐控件 UI 审计（改前快照）

基线：`9ff43be`（`ui/liquid-glass`）；只依据源码、工程和工作流，**不是截图或运行结果**。每行 `#` 后是源码定位符，便于在改动前后对照。路径缩写：`VC/` = `RideDeck/ViewControllers/`，`V/` = `RideDeck/Views/`，`T/` = `RideDeck/Theme/`，`CP/` = `RideDeck/Services/CarPlayCore/`，`Rel/` = `RideDeck/Services/Releases/`。多条同类字段在共用实现下仍列出实际名称；条件出现与否以原代码为准。

状态：**已**＝已有对应规则；**部分／遗漏**＝缺的层或控件；**系统**＝保留系统 API；**特殊**＝实时、地图、媒体、导出等不混用 UI 材质；**不适用**＝基线没有所描述的独立控件。业务栏的「否」指拟调整 UI，不替换原字段、条件、图标、事件或回调。

## 1. 爱车首页（`VC/HomeViewController.swift`）

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| H01 | `#setupHeader` RideDeck 标题、表头 | 22pt 半粗、UIFontMetrics、共用 backdrop；窄时标题另起一行 | 已，极大字体下胶囊仍在同一行 | 沿用 Token；大字调整胶囊轴向 | 否 |
| H02 | `#blePill` 蓝牙胶囊 | 原 BluetoothGlyph + 自定义按钮，状态函数直接填色 | 部分，旧胶囊描边与字体 | 共用轻量状态表面、字级和 44pt 热区 | 否；蓝牙动作不变 |
| H03 | `#wifiPill` Wi‑Fi 胶囊 | 原 Wi-Fi 图标 + 自定义按钮，状态函数直接填色 | 部分，同 H02 | 同 H02；保持状态与 VoiceOver 文案 | 否；Wi-Fi 动作不变 |
| H04 | `#heroCard` 车辆卡片 | `rd_card` 外层；内容与圆角一部分数字写死 | 部分：卡面已、内层未全统一 | 保留共享外层，收敛了的间距用 Token | 否 |
| H05 | `#bikeNameLabel` 车型名 | 17pt heavy 一行、车型来自 Vehicle | 部分，字体不随类别扩展 | 区块样式，可换行 | 否 |
| H06 | `#switchButton` 切换车辆 | 旧手工 inset/corner；原 action sheet | 遗漏按钮封装；Sheet 系统 | 共用次按钮；保持车辆选择和锚点 | 否 |
| H07 | `#bikeStage` 车辆大图、剪影 | `UIImageView` fit、固定舞台范围、`V/BikeSilhouetteView.swift` 绘制 | 特殊：媒体框，不重画资产 | 依安全区宽度估算尺寸，保留解码和等比缩放 | 否 |
| H08 | `#heroWatermark` 大字水印 | 90pt 黑体、低对比作背景 | 特殊：装饰，不是阅读字段 | 用专门字号/配色，不吃动态字号、不被 VoiceOver 重读 | 否 |
| H09 | `#todayTiles` 最高时速 | 自绘实底格、固定数字字号 | 部分，未复用 inset 卡面 | 共享 inset、等宽读数、大字换行 | 否 |
| H10 | `#todayTiles` 最大倾角 | 同 H09；原倾角色 | 部分 | 同 H09，保留倾角橙 | 否 |
| H11 | `#todayTiles` 总里程 | 同 H09；原距离单位 | 部分 | 同 H09，保留单位和格式 | 否 |
| H12 | `#qaSpeedLabel` 实时速度 | 共用小卡，横排四列；数值会缩小 | 部分，窄/大字无换列 | 4→2→1 列、等宽读数、速度绿 | 否 |
| H13 | `#qaLeanLabel` 实时倾角 | 同 H12、倾角橙 | 部分 | 同 H12 | 否 |
| H14 | `#qaGLabel` 实时 G 值 | 同 H12、中性数字 | 部分 | 同 H12，不改符号与精度 | 否 |
| H15 | `#qaAltLabel` 实时海拔 | 同 H12、海拔蓝 | 部分 | 同 H12 | 否 |
| H16 | `#castCard` RideDeck 投屏卡片及状态 | 共用卡面；标题固定，状态与标题抢宽 | 部分 | 样式化标题/状态，窄屏退让 | 否 |
| H17 | `#castPreview` 地图图标占位、虚线边框 | `UIView`、独立填色及 `CAShapeLayer`；不是真地图 | 部分 | 共用 inset 底；保留有语义的虚线、图标、黑色视频界面 | 否 |
| H18 | `#refreshCastUI` Wi-Fi 已就绪，点击启动 CarPlay | 状态分支切 UILabel，未走语义字体 | 部分 | 文案原样、可换行放大；不改切换条件 | 否 |
| H19 | `#castActiveLabel` CARPLAY ACTIVE / `castButton` | 黑色媒体占位与字距；按钮状态手填底色、描边 | 部分 | 黑色媒体保留；统一按钮与黑底文字 Token | 否 |
| H20 | `#weatherRow` 天气与来源按钮 | 原图标、固定小字和系统按钮 | 部分 | 字级、轻按钮；原弹窗保留 | 否；不改天气启停 |
| H21 | `#recentCard` 最近骑行／查看全部／小轨迹 | 共享卡面＋`V/RideRouteMap.swift` 缩略图与旧地图状态标签 | 部分／特殊：只改外壳 | 标题及提示走共享 Token；地图位图和取景保持 | 否 |
| H22 | `#setupScroll` 首页主滚动 | bottom = VC safeArea；内容有尾距 | 已，需按真实 dock 复核 | 显式复查 inset、横屏与动态布局 | 否 |

## 2. 记录列表（`VC/RecordsViewController.swift`）

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| R01 | `#setupHeader` 标题「骑行记录」 | 22pt Token；独立背景和固定表头高度 | 部分 | 共用 header 表面，高度随字体 | 否 |
| R02 | `#manageButton` 管理／完成 | 系统字按钮，固定字级 | 部分 | 共用轻按钮＋目标尺寸 | 否 |
| R03 | `#selectAllButton` 全选／取消全选 | 同 R02 | 部分 | 共用次按钮；原显隐保留 | 否 |
| R04 | `#deleteButton` 删除／确认 | 系统字按钮＋原生 destructive Alert | 部分／系统 | 危险色 Token；不改角色 | 否 |
| R05 | `#recordCard` 日期、箭头/勾选 | Row 表面，手工箭头文字及中等字号 | 部分 | 日期可换行，保留按选中态换图标 | 否 |
| R06 | `#metric` 里程、时长、最大倾角 | 等宽字固定，1×3 横排 | 部分 | 语义字号与列数适配，保留 ° 和字面单位 | 否 |
| R07 | `#recordCard` 卡片、分割线 | 每条轻量 `rd_card(.row)`；**行间距代替实体分割线** | 已，不需要添线 | 保持一层列表背景及 12pt 间距，不做每行模糊 | 否 |
| R08 | `#buildEmptyState` 图标、暂无记录、开始提示 | 空图标+固定小字，独立 Stack | 部分 | 各字级 Token、可换行，沿用图标 | 否 |
| R09 | `#reload` 筛选 | 没有筛选入口/筛选器；管理是勾选，不是过滤 | 不适用 | 不增字段或筛选功能 | 否 |
| R10 | `#setupScroll` 列表滚动 | 原生 scroll + safe-bottom | 已，仍须核对 dock | 使用实际遮挡余量；检查管理最后一条 | 否 |

## 3. 骑行详情、展开地图与时间线

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| D01 | `VC/RideDetailViewController.swift#backButton` 顶部返回 | 44pt 自定义圆形按钮，有共享表面 | 部分：表头左右贴 view、顶部固定高 | 统一圆形图标按钮，safe 左右栏、原返回 | 否 |
| D02 | 同文件 `#shareButton` 右侧圆钮 | **分享** `square.and.arrow.up`，不是占位或禁用控件 | 部分 | 同 D01，保留分享回调和可访问性名称 | 否 |
| D03 | 同文件 `#titleLabel` 骑行详情 | 17pt 固定居中 | 部分 | 区块字级/可换行，栏高可扩张 | 否 |
| D04 | 同文件 `#dateMainLabel` 骑行日期 | 固定 bold 日期标签 | 部分 | 字级/换行 | 否 |
| D05 | 同文件 `#dateSubLabel` 日期时间含秒 | `yyyy 年 MM 月 dd 日 HH:mm:ss`；不是另一枚秒控件 | 部分 | 副字级/换行，不动格式器 | 否 |
| D06 | 同文件 `#mapCard`, `#mapView` 轨迹容器 | 共享外卡＋内层 **Apple MapKit `MKMapView`**；高德是外部线路/导航入口 | 部分／特殊 | 只改外壳和安全区控件位置；原外链/MapKit 不变 | 否 |
| D07 | 同文件 `#viewFor` 起点、终点、回放针 | 原生 `MKMarkerAnnotationView`＋轨迹颜色 | 系统／特殊 | 保留标记形状、选择和坐标；不做玻璃标记 | 否 |
| D08 | 同文件 `#mapButtons` 右侧倾角按钮 | 旧实底连体，选中橙底黑字 | 部分 | 共用实底地图控件及选中对比 | 否 |
| D09 | 同文件 `#expandMapButton` 全屏地图钮 | `.plain` config 和明确大小 | 部分 | 与 D08 共表面，状态图标不变 | 否 |
| D10 | 同文件 `#mapButtonsDivider`, `#leanSummary` 分隔、无逐点倾角说明 | 独立 1px 和手填实底；倾角地图小徽标类 | 部分 | Token 分线 / 内嵌提示；地图徽标为地图数据标注 | 否 |
| D11 | 同文件 `#replaySlider` 进度滑块 | 原生 UISlider、橙色轨道 | 系统；周围按旧按钮布局 | 保留跟踪事件、min/max；只设置主题色和热区 | 否 |
| D12 | 同文件 `#replayLabel` 拖动进度条… | 两种原提示＋实时回放数值；固定 13pt | 部分 | 说明字级可换行；两句原样 | 否 |
| D13 | 同文件 `#timelineButton` 骑行时间线 | 原生标题按钮 | 遗漏共享样式 | 次按钮、横窄垂直排列 | 否 |
| D14 | 同文件 `#navigateButton` 去这里 | 原生橙色标题按钮；原 action sheet | 遗漏共享样式 | 主要/次动作区分；保留地图选择 | 否 |
| D15 | 同文件 `#vehicleNameLabel` 车型（例如 150AURA） | 记录的 `vehicleName`，非写死 150AURA | 部分 | 字级/换行 | 否 |
| D16 | 同文件 `#heroCard` 骑行里程、大数字、单位 | 共用卡；大读数 56pt 硬值 | 部分 | 大读数单独 Token、等宽，允许尾部单位布局退让 | 否 |
| D17 | 同文件 `#dataCard`, `#speedCard`, `#altitudeCard` 数据、两图与倾角分栏 | 共用外卡；图例/分线/倾角格有旧样式 | 部分／特殊 | UI 标题、分隔、内格收敛；`V/ChartView.swift` 绘图不变 | 否 |
| D18 | 同文件 `#backToListButton` 返回列表 | 自定义描边+实底 | 部分 | 共用次按钮 | 否 |
| D19 | 同文件 `#shareDataButton` 分享线路 | 自定义描边+实底 | 部分 | 共用次按钮 | 否 |
| D20 | 同文件 `#deleteRecordButton` 删除 | 自定义描边+系统红 | 部分 | 危险次按钮，原确认框 | 否 |
| D21 | 同文件 `#setupScroll`, `#toggleExpandedMap` 主 scroll、展开地图 | 紧凑图在滚动内，展开时复用同一 mapPanel | 部分，展开后图层控件对安全区要明确 | 保留复用与 dismiss；锚安全边，底栏只作用在原 Tab 上 | 否 |
| D22 | `VC/RideTimelineViewController.swift#buildSections` 记录标记、起/终点、估计停留、重新开始及操作 | 共用 SettingsPage；原生查看/去这里/编辑/删除/错误框 | 已／系统 | 继承列表与安全区修正，不改事件或保存 | 否 |
| D23 | `VC/RideSharing.swift`、`VC/RideSharePoster.swift` GPX／分享图片／高德／底图加载与异常 | 系统 action sheet/分享/Alert；分享图独立导出绘制 | 系统／特殊 | 不改分享图渲染、精度、隐私和外部地图 | 否 |

## 4. 设置及下级页

下表的「列表」是 `CP/SettingsUI.swift#SettingsPageController`，含原生 insetGrouped、`UIListContentConfiguration`、`rd` 行背景；标题/页脚由 UITableView 管。每个下级仍以下列入口和源文件为准。

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| S01 | `VC/SettingsViewController.swift#RDSettingsPageHost` 标题「设置」及承载表格 | 顶层 `GlassNavigationController`；子表四边贴宿主 bounds | **遗漏：底部不直接约束 safeArea**，由嵌套 VC 自动 inset 推断 | 表格安全底边＋可计算滚动尾距；防应用两次 | 否 |
| S02 | 同文件 `#buildSections` 车辆与连接（组标题） | 原生组标题 | 系统 | 保留系统字级与标题结构；共用组间距 | 否 |
| S03 | 同段 车辆管理 | 标准列表 disclosure＋车辆数 | 已 | 共用行样式/大字，入口不改 | 否 |
| S04 | 同段 保养与补能 | 标准列表 disclosure | 已 | 共用行样式/大字 | 否 |
| S05 | 同段 当前车辆 | valueCell 名称 | 部分，固定行布局易挤长名 | 允许系统文本换行 | 否 |
| S06 | 同段 仪表蓝牙 | action 行 + 动态 detail | 已 | 同 S05，保留实时状态与动作 | 否 |
| S07 | 同段 仪表 Wi-Fi | action 行 + 动态 detail | 已 | 同 S06 | 否 |
| S08 | 同段 自动加入仪表 Wi-Fi | `UISwitch` accessory | 系统 | 保留系统 thumb、辅助功能和 `.valueChanged`，配置视图不挤压标题 | 否 |
| S09 | 同段 当前车辆 · 仪表绑定 | 原生组标题＋页脚 | 系统 | 区分绑定/实时文案不变 | 否 |
| S10 | 同段 Wi-Fi 名称 | valueCell 可变 SSID | 部分 | 允许名称换行，保留「未绑定」 | 否 |
| S11 | 同段 蓝牙绑定 | valueCell 可变说明 | 部分 | 同 S10 | 否 |
| S12 | 同段 编辑此车辆的连接 | disclosure，`showConnection: true` | 已 | 共用行，不改入参 | 否 |
| S13 | 同段 说明小字 | 当前车辆、输出以及其他组的 native footer | 系统 | 保留原多行页脚 | 否 |
| S14 | 同段 输出与投屏（组标题）、当前输出行 | 原生组＋状态 detail action | 已 | 共用行/大字，动作不变 | 否 |
| S15 | 同段 蚂蚁 ANT BMS、当前车辆的输出设置 | 原生列表两入口 | 已 | 各目标见 S24/S30 | 否 |
| S16 | 同段 启动与后台 | 自动启动、锁屏保持 CarPlay、重连、后台记录、实时轨迹五开关和说明 | 系统／已 | 保留 UISwitch，统一容器和说明字级 | 否 |
| S17 | 同段 骑行记录 | 倾角阈值 ChoiceMenu、当前阈值、组页脚 | 部分 | 共用下拉按钮外观，原选项不变 | 否 |
| S18 | 同段 外观 | 深色主题、显示爱车天气两开关 | 系统 | 保留菜单位置和现有主题偏好 | 否 |
| S19 | 同段 单位与隐私 | 距离单位、分享隐私开关、页脚 | 系统／部分：ChoiceMenu 独立样式 | 共用菜单及 Swift/系统动态字号 | 否 |
| S20 | 同段 关于与诊断 | 关于、日志、MFi 状态及导入入口 | 已 | 见 S35–37 | 否 |
| S21 | `VC/VehicleManagementViewController.swift#VehicleRowView` 车辆管理 | 列表＋手填车辆名与备注/当前标识、缩略图、添加/编辑/切换动作 | 部分 | 共用字级、布局、占位和图标；保留车辆顺序和图片内容 | 否 |
| S22 | 同文件 `#VehicleEditViewController` 新增／编辑／绑定 | 车辆名称、车型和备注、设置/恢复图片；当前 Wi-Fi、SSID/密码/频道；选蓝牙/名称/标识；专属输出、手把学习/映射、手账、设当前、删除 | 部分，输入行布局混用；相册/确认是系统 | 收敛到共用 field/choice/行样式；不改密码、授权或学习 | 否 |
| S23 | `VC/VehicleCareViewController.swift#buildSections` 保养与补能 | 车辆/最近仪表里程/App 里程/机油提醒/胎压/油耗；换油周期、记一笔、历史无记录/详情 | 已／系统 | 继承组/输入可读性；保留输入弹窗与换油校验 | 否 |
| S24 | `VC/SettingsViewController.swift#RDOutputSettingsViewController` CarPlay / iPad 接收端 | 设置车辆、连接模式、输出方式、实际输出、启动/停止、全屏、当前画布、输出状态；搜索/等待/选 iPad | 部分 | 共用 ChoiceMenu/状态行 + bottom；原分支保留 | 否 |
| S25 | 同控制器 投屏画面、仪表显示与范围 | 方向、比例、跟随分辨率、画面上限、仪表显示分段、车速刷新档、遥测布局/皮肤、范围说明 | 部分，分段按钮及皮肤 tile 独立 | 收敛分段/皮肤外壳到 Token，原配置不动 | 否 |
| S26 | 同控制器 外观、音频、浏览器 / AirPlay | 图标大小、外观、右驾、声音、路由；端口、HTTPS、性能、触点、证书、复制地址、AirPlay picker | 部分／系统 | 输入下拉统一；保留系统 AirPlay 样式与行为 | 否 |
| S27 | 同控制器 仪表/接收配置 | IP、PXC 初始画布、极核画布、帧率/视频模式，随车型显隐 | 部分 | 输入行和下拉统一；不改 frames/协议 | 否 |
| S28 | `VC/RDDashboardSkinViewController.swift` 皮肤预览 / 设置 | 真实渲染缩略图、当前/使用、地图示例、最大速度、读数选项含时间、中央地图、CarPlay 侧栏、恢复默认 | 已／部分，共用表格，预览是媒体 | 统一壳及菜单；不改绘制、读数和最大速度保存 | 否 |
| S29 | `VC/TelemetryLayoutViewController.swift` 布局编辑 | scroll 卡片、预览框、速度/倾角/G/BMS 等编辑、按钮/缩放手柄 | 部分／特殊 | 样式/安全区，手柄仍按原命中、预览坐标不动 | 否 |
| S30 | `CP/ANTBMSController.swift#settingsPage` ANT 主/实时 | 开关、当前状态/设备、实时电池方格、卡片显示、电池详情 | 部分，`CP/BMSLiveSummaryView.swift` 自绘实底 | 风格只改 Summary 和行组件，不改服务控制器 | 否 |
| S31 | `CP/ANTBMSController.swift#device` BMS 设备 | 当前、重连／清除、扫描、等待、附近设备、导航 | 已，系统状态行/确认 | 继承列表；不改扫描和连接 | 否 |
| S32 | `CP/ANTBMSController.swift#card`；`CP/BMSCardPreviewView.swift` | 布局/顺序、布局预览、快捷布局、显示项和告警；预览渲染黑背景 | 部分／特殊 | 统一预览外角和列表；不改 BMS 绘制/数据 | 否 |
| S33 | `CP/BMSCardOrderViewController.swift` 字段顺序 | 原生 UITableView 编辑/重排＋`GlassListStyle` | 已／系统，滚动尾距未验证 | 与宿主相同 dock 余量，保留原重排 | 否 |
| S34 | `VC/RDHTTPSSettingsViewController.swift` | 模式、DuckDNS 域名/Token、导入 P12 及密码、更新 DNS、结果 | 部分／系统 | 共用输入和菜单，不改证书、令牌、文件权限 | 否 |
| S35 | `VC/RDIdentityImportViewController.swift` | 状态、选取文件、备用导入、内置身份/清除；系统文件选择 | 已／系统 | 只继承列表；文件和身份业务不动 | 否 |
| S36 | `VC/AboutViewController.swift#identityCard` 及开源许可 | 品牌卡、检查更新、版本历史、许可、GitHub 出站；手工品牌字级 | 部分 | 品牌卡面、字级复用；URL 保留 | 否 |
| S37 | `VC/LogViewController.swift#logView` | UITextView、大小/崩溃、刷新/复制/分享完整/清空；手填边框 | 部分／系统 | 共用 inset 与动态等宽字；不改导出文件名或内容 | 否 |
| S38 | `Rel/AppReleaseViews.swift` 版本与下载 | SwiftUI List/NavigationStack、版本详情 GlassCard、下载/进度/错误/分享/保存；按钮、说明块仍有旧配色 | 部分／系统 | 复用卡面、按钮与字级；保持任务/签名验证与系统 Sheet | 否 |
| S39 | `VC/RDCarPlayDisplayViewController.swift` 全屏查看／控制及 iPad | 视频黑底＋状态、原生退出/PiP 按钮，安全区 | 部分／特殊 | 统一深色工具按钮，不碰视频触控和 PiP | 否 |

## 5. 我的页（`VC/MineViewController.swift`）

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| M01 | `#profileCard` 顶部品牌卡 | `rd_applyCardStyle(.inset)` 在列表 row 内，只有实底 | 部分 | 共享卡面；避免自定义卡外面再叠一层行表面 | 否 |
| M02 | `#appIconView` 汽车图标 | `car.fill`，56pt 原色 | 已；尺寸是品牌图形 | 保留图标；共用品牌 Token | 否 |
| M03 | `#appNameLabel` RideDeck | 固定 22pt 字 | 部分，没跟 Dynamic Type | 共用标题字级/居中多行 | 否 |
| M04 | `#versionLabel` 版本 | `.preferredFont(.footnote)`，未开启持续缩放 | 部分 | 共用副标题/字号变化；内容不改 | 否 |
| M05 | `#summaryLabel` 车辆数／骑行次数／总里程 | 一段动态文本、允许多行但未跟随字级 | 部分 | 文字可换行和缩放，原三统计文本顺序 | 否 |
| M06 | `#buildSections` 应用信息／应用名称 | 原生组标题＋info | 已／系统 | 共用行；名称字段不变 | 否 |
| M07 | 同段 应用信息／版本 | 原生 info | 已／系统 | 版本文本不改 | 否 |
| M08 | 同段 我的数据／车辆数量 | 原生 info | 已 | 大字适配继承列表 | 否 |
| M09 | 同段 我的数据／骑行次数 | 原生 info | 已 | 同上 | 否 |
| M10 | 同段 我的数据／总里程 | 原生 info | 已 | 同上 | 否 |
| M11 | 同段 支持开发／请我喝杯咖啡 | disclosure＋`cup.and.saucer.fill` | 已 | `VC/CoffeeSupportViewController.swift` 中支付宝/微信、扫码卡/保存/失败沿用列表、白码边留原样 | 否；不改支付或相册 |
| M12 | 同段 更多／车辆管理 | 原生组标题＋disclosure | 已 | 同 S21 | 否 |
| M13 | 同段 更多／关于 | disclosure | 已 | 同 S36 | 否 |
| M14 | 同段 更多／日志（末行） | disclosure；嵌套表格底贴 host | **遗漏：可能被 dock 遮挡** | 与 S01 同修，滚动时可操作最后一条 | 否 |

## 6. 全屏骑行专注（`VC/RideHUDViewController.swift`）

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| F01 | `#closeButton` 返回/退出 | 手工圆角/阴影，leading 贴 view | 遗漏统一按钮/横屏安全 | 共用深色圆面、safe 左、保留退出确认 | 否 |
| F02 | `#statusStack` 骑行专注模式和状态点 | 固定 13pt，重复脉冲已监听减弱动态 | 部分 | 深色标题背景、字级、空间制约；脉冲规则保留 | 否 |
| F03 | `#speedValueLabel` 速度胶囊 | `glassPill(.live)` 深色实底，固定值字级 | 部分／特殊 | 共用专注样式/等宽，速度绿；避免实时模糊 | 否 |
| F04 | `#leanValueLabel` 倾角胶囊 | 同 F03 | 部分／特殊 | 保留倾角橙 | 否 |
| F05 | `#gValueLabel` G 值胶囊 | 同 F03 | 部分／特殊 | 中性色与标签尺寸，原小数精度不改 | 否 |
| F06 | `#mapSwitchButton` 第四格 | **地图↔CarPlay 切换**，不是空备用位；固定 48pt | 部分 | 深色图标控件、保留状态色/事件 | 否 |
| F07 | `#setupMapLayer` 地图与离线轨迹底层 | `MKMapView`、`RideTraceView` 铺满、后者 RGB 写死 | 特殊 | 媒体画面仍铺满，离线背景归入 Focus；不动轨迹/定位 | 否 |
| F08 | `#altitudePill` 海拔卡片 | 深色共用 .live、固定底偏移和字号 | 部分 | 按底排控件上缘定位、字级/读数蓝 | 否 |
| F09 | `#mapModeButton`, `#offlineHint` 离线轨迹按钮和提示 | 旧透明黑底＋12pt 圆角，固定宽 | 遗漏 | 深色按钮/字级；安全底边，自适应宽 | 否 |
| F10 | `#fab` 右下角菜单 | 旧尺寸控制与橙色被手填 | 部分 | 保留圆形图标和展开事件，统一主题与 safe trailing | 否 |
| F11 | `#dock` 计时 / 暂停 / 地图 / 画中画 / 完成和标记 | 同一 dock；旧按钮与间距，宽度受屏幕约束不足 | 部分 | 同一深色规范，透明度/选中样式与行高，窄屏布局复核 | 否 |
| F12 | `#markerToast`, `#carPlayStatus` Toast／CarPlay 载入 | 手填半透明底和固定 210×38，加载文字叠视频 | 遗漏 | Toast 使用共用实底 Focus + 内边距/多行；不改自动消失及画面生命周期 | 否 |

## 7. 安装方向与自定义校准（`V/LeanCalibrationView.swift`）

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| L01 | `#refreshMaterial` 遮罩 | 黑 0.55；辅助开关切实底 | 部分 | Focus scrim Token；继续响应两种辅助开关 | 否 |
| L02 | `#card` 弹窗卡面 | 共用 `.live`（总是实底），safeArea 内的可滚卡片 | 部分 | 复用专注深色玻璃/实底分支；不变弹出关闭流程 | 否 |
| L03 | `#titleLabel` 选择手机安装方向 | 22pt 固定、两种模式共用 label | 部分 | 标题 Token、可多行 | 否 |
| L04 | `#hintLabel` 副标题 | 固定橙色 | 部分 | 深色强调文字 Token 与动态字级 | 否 |
| L05 | `#mountTiles` 正放 | `LeanMountTile` 含原方向 glyph，旧 12pt/白色手工底 | 遗漏 | 共用 Focus 内嵌卡和 44pt 热区，保留图形与事件 | 否 |
| L06 | 同段 倒放 | 同 L05 | 遗漏 | 同 L05 | 否 |
| L07 | 同段 顶部朝左 | 同 L05 | 遗漏 | 同 L05 | 否 |
| L08 | 同段 顶部朝右 | 同 L05 | 遗漏 | 同 L05 | 否 |
| L09 | `#refreshSelection` 选中描边／底色 | 手填橙 tint 和白描边，有 VoiceOver selected | 部分 | Token 选中色和全不透明背景；保留 selected trait | 否 |
| L10 | `#detailLabel` 说明 | 固定 12pt 半透白 | 部分 | 多行辅助文字 Token | 否 |
| L11 | `#customButton` 自定义校准／返回选项 | 旧白色文字按钮 | 遗漏 | 共用深色次按钮；大字以纵向分布 | 否 |
| L12 | `#actionButton` 开始骑行／确认直立 | 旧橙字，灰禁用 | 遗漏 | 共用主动作的启用/禁用样式，阶段规则不动 | 否 |
| L13 | `#skipButton` 跳过 | 旧半透明白文字按钮 | 遗漏 | 共用深色轻按钮与可点高度 | 否 |
| L14 | `#dial`, `#makeChip`, `#render` 校准进度环／步骤／错误 | 几何环 + 原手机/箭头动画，步骤格旧 fill | 部分／特殊 | 进度色/步骤格 Token；减弱动态只停动画，不动采样 | 否 |
| L15 | `#setup` 窄屏／横屏安全 | 自有 `UIScrollView(.never)` 已四边 safeArea；卡片随 content 高度扩张 | 已／部分 | 保留短高滚动；大字适配栅格/按钮行 | 否 |

## 8. 全局底栏（`VC/MainTabBarController.swift`、`V/RideTabDock.swift`）

| ID | 文件定位 / 控件 | 改前实现 | 状态、原因 | 处理 | 业务改动 |
|---|---|---|---|---|---|
| T01 | `MainTabBarController#installDock` UITab 容器、悬浮底栏 | 原 `UITabBarController` 实际负责导航，系统栏隐藏（iOS 18 public API guard）；safe-bottom 浮层 | 已／部分 | 保留公开 API 与导航；实际几何供滚动页算尾距 | 否 |
| T02 | `#home.tabBarItem` 爱车 | 同款 UIButton、house / house.fill、selected trait | 已 | 图标与名称原样；动态字/读屏 | 否 |
| T03 | `#records.tabBarItem` 记录 | 同款、chart.xyaxis.line | 已 | 同 T02 | 否 |
| T04 | `#ridePlaceholder` 中间橙圆「骑行」 | 圆和字同按钮；caption 单行可压到 70%，圆区固定高 | 部分，极大字和宽度要复核 | 可扩张文字区/安全宽度；图和字不重叠、原草稿/HUD 流程 | 否 |
| T05 | `#settings.tabBarItem` 设置 | 同款、gearshape / gearshape.fill | 已 | 同 T02；重点核对末行 | 否 |
| T06 | `#mine.tabBarItem` 我的 | 同款、person / person.fill | 已 | 同 T02；重点核对日志末行 | 否 |
| T07 | `#updateContentInsets` dock 与 scroll | 只改选中 VC 的额外 safeArea，未检实际嵌套 table 末行 | **遗漏** | 设置/我的及子表 safe-bottom＋明确滚动尾距，减去系统已给空间；测横屏/切换 | 否 |
| T08 | 同文件 草稿恢复/确认/错误 | 3 个 UIAlertController（继续、保存、丢弃、失败） | 系统 | 公开系统外观与原角色，不改延迟或读写 | 否 |

## 共用控件和原生弹窗（按实际实现，不新增系统仿制件）

| ID | 文件定位 / 类别 | 改前实现 | 状态、原因 | 处理 / 配置 | 业务改动 |
|---|---|---|---|---|---|
| C01 | `T/GlassSurface.swift#GlassNavigationController` 导航栏、工具栏 | iOS 26 原生 scroll edge；旧系统 appearance blur/solid；SwiftUI toolbar 原生 | 已／系统 | 保留 standard/compact/scrollEdge、tint 和阴影策略；不改按钮项及位置 | 否 |
| C02 | `T/GlassSurface.swift`, `T/GlassCard.swift`, `V/UIKitHelpers.swift` 卡片 | 共用 Token；UIKit role 和 SwiftUI 分别渲染；页面仍手填卡边 | 部分 | 所有外壳和内嵌表面复用，只有这处 UIKit 容器构造 UIVisualEffectView | 否 |
| C03 | `V/UIKitHelpers.swift#rd_label` 字体 | 固定字号；少数页面另行缩放 | 遗漏默认策略 | 统一 UIFontMetrics；固定尺度仅装饰/地图绘制例外 | 否 |
| C04 | `V/UIKitHelpers.swift` 主/次/图标按钮、状态胶囊 | 前几轮无通用按钮，页面手填 inset/shadow/颜色 | 遗漏 | 增加样式入口，不新建导航和不替换 target/action | 否 |
| C05 | `CP/SettingsUI.swift#cellForRowAt` 列表行、分线、组头/页脚 | `GlassListStyle` 已用、native accessory；字体和 custom 包装不完全一致 | 部分 | 系统默认行高、可换行、共用 divider；保留 disclosure/check/重排 | 否 |
| C06 | `CP/SettingsUI.swift#SettingsRow.control` 开关和 AirPlay 控件 | UISwitch / AVRoutePickerView 放原生 accessory，不是 SwiftUI 自绘 Toggle | 系统 | 不改开关 thumb 或回调；保留系统强调色，处理旁边文字和空间 | 否 |
| C07 | `VC/RideDetailViewController.swift#replaySlider` 滑块 | UISlider | 系统 | 只配最小/最大轨道 tint 及最小 target；原 thumb 和事件 | 否 |
| C08 | `CP/SettingsUI.swift#SettingsRow.field` 普通输入框；日志滚动文本 | UITextField 手工表单行，UIAlert textFields 系统；日志 UITextView | 部分／系统 | 复用字段字号/边距；键盘、secure、contentType、return key 不动 | 否 |
| C09 | `CP/SettingsUI.swift#SettingsSegmentedControl` 分段 | 为三个仪表模式实现的现有 UIControl，部分 Token，固定 indicator 尺寸 | 部分 | 保留原选/换逻辑，Token 和纵/横大字布局 | 否 |
| C10 | `CP/SettingsUI.swift#ChoiceMenu` 下拉菜单 | 原生 UIMenu + `.plain` UIButton，独立 inset，accessory frame 手算 | 部分／系统 | 只改按钮字号/间距/可点尺寸，长标题可读；保留 UIMenu action | 否 |
| C11 | `V/LeanCalibrationView.swift`, `Rel/AppReleaseViews.swift`, `VC/RideSharePoster.swift` 进度条/加载态 | 校准自绘环；SwiftUI ProgressView；海报 Alert | 部分／系统 | 只改可配置 tint/type；不改进度和取消 | 否 |
| C12 | `VC/RideHUDViewController.swift#markerToast` Toast/HUD | 旧固定尺寸 Label | 遗漏 | 同 F12；不新增队列或计时 | 否 |
| C13 | `VC/RecordsViewController.swift`, `VC/HomeViewController.swift`, `VC/RideDetailViewController.swift`, `Rel/AppReleaseViews.swift` 空态／错误／加载 | 无骑行、天气失败、CarPlay 未就绪、无轨迹、更新错误各自 Label | 部分 | 共享动态字号/文字角色；各自原状态判定不变 | 否 |
| C14 | `VC/VehicleManagementViewController.swift`, `VC/VehicleCareViewController.swift`, `VC/RDHTTPSSettingsViewController.swift`, `VC/RDIdentityImportViewController.swift`, `VC/RDDashboardSkinViewController.swift` Alert/确认 | 原生：按键学习、选择蓝牙、Wi-Fi 使用/密码/解绑、图片恢复/车辆删除、换油/补能输入、P12/HTTPS/导入、仪表速度 | 系统 | 不改 roles/文本/输入；系统材质，无 KVC/私有层 | 否 |
| C15 | `VC/MainTabBarController.swift`, `VC/HomeViewController.swift`, `VC/RecordsViewController.swift`, `VC/RideDetailViewController.swift`, `VC/RideHUDViewController.swift`, `VC/RideTimelineViewController.swift` Alert/action sheet | 原生：草稿、天气/车辆选择/CarPlay 失败、记录删除/失败、导航/分享、退出/空骑行、标记增改删 | 系统 | 保留 cancel/destructive、popover anchor、原提示和回调 | 否 |
| C16 | `VC/LogViewController.swift`, `VC/CoffeeSupportViewController.swift`, `VC/AboutViewController.swift`, `VC/TelemetryLayoutViewController.swift`, `CP/ANTBMSController.swift`, `CP/SettingsUI.swift`, `VC/SettingsViewController.swift` Alert | 原生：日志清空/错误、微信保存/权限、更新、布局恢复、BMS 状态/确认、滑删确认、接收说明 | 系统 | 原生背景，不增加 tint 侵入系统弹窗 | 否 |
| C17 | `Rel/AppReleaseViews.swift`, `VC/RideSharing.swift`, `VC/RideSharePoster.swift`, `VC/LogViewController.swift`, `VC/RDIdentityImportViewController.swift`, `VC/RDHTTPSSettingsViewController.swift`, `VC/VehicleManagementViewController.swift` Sheet / 分享 / 文件和照片选择 | SwiftUI `.sheet`、UIActivity、File/Photos picker，部分展示在 popover | 系统 | 保留 native detents/权限、锚点与文件流程；App 内容用共享表面 | 否 |
| C18 | `V/RideRouteMap.swift`, `V/ChartView.swift`, `V/RideTraceView.swift`, `V/TelemetryMapBackdrop.swift`, `CP/H264Surface.swift` 数据绘制 | MapKit 或自绘标注/折线/网格/视频像素，不等于 UI 卡片 | 特殊 | 只改属于 App 的边框/说明，保留数据渲染色标和画面管线 | 否 |

## 改前遗漏清单与实施顺序

1. **底栏优先（S01、M14、T01/T04/T07、H22/R10/D21/S29/S33）**：设置和我的使用嵌套 `UITableViewController`，现有容器只增导航 VC safeArea、内嵌表格仍贴物理底边，源码不能证明尾行露出。给表格独立可复算的底部空间，以 dock 上沿为界扣除已预留部分；原生滚动指示器也避让。顺带检查普通 scroll、键盘和全屏弹窗各自边界，不用一个固定 100pt 全局补丁。
2. **入口统一（C02–C10、H02–H21、R01–R08、D01–D20、S17–S38、M01–M05）**：多数外卡已共享，旧实现集中在内嵌格、按钮、输入/下拉、工具条、固定字级、少数表格自绘子视图。利用同一个容器和字级补齐并在页面调用点复查，不仅改组件文件。
3. **专注场景（F01–F12、L01–L15）**：深色实底实时控件与深色校准卡分角色；改安全区、控件尺寸、选中状态和遮罩，不模糊视频或重画轨迹。动态图像、原生地图标记、支付 QR、外部分享图、系统确认/选择器是明确例外。
4. **源码与 CI（C01/C11/C14–C18）**：旧样式残留扫查、底栏计算/动态栅格回归、iOS 26 API 扫描和真实 Xcode 26 编译。iOS 16 最低部署目标保留；没有截图/设备结果之处只标「待验证」。

「筛选控件」「内置高德地图容器」「无动作的占位圆钮」「空备用格」未在基线找到对应实现，分别见 R09、D06、D02、F06；按实际功能审计，不补新功能。
