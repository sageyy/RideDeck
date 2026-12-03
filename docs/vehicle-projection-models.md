# 车型与仪表投屏目录

核对日期：2026-12-03。这里是用于选择仪表配置的目录，不是 RideDeck 实机兼容清单。厂商的导航投屏一般指官方 App 的功能，不等于所有年款、配置或固件都能接收 RideDeck 的完整 CarPlay 画面，也不代表所有地区都仍有现货。型号应与车辆实际的仪表一致。

| 品牌 | 车型 / 仪表 | 资料与验证范围 |
| --- | --- | --- |
| 春风 | 150AURA、450SR 6.2 寸版、450SR-S、450MT、675SR-R、675NK、700MT、800MT-X | 春风公开产品页注明 MotoPlay / 全屏导航：[150AURA](https://www.cfmoto.com/motorcycles/150AURA)、[450SR](https://www.cfmoto.com/motorcycles/450SR)、[450SR-S](https://www.cfmoto.com/motorcycles/450SR-S)、[450MT](https://www.cfmoto.com/motorcycles/450MT)、[675SR-R](https://www.cfmoto.com/motorcycles/675SR-R)、[675NK](https://www.cfmoto.com/motorcycles/675NK)、[700MT](https://www.cfmoto.com/motorcycles/700MT)、[800MT-X](https://www.cfmoto.com/motorcycles/800MT-X)。PXC 尺寸随连接协商。 |
| 张雪机车 | 500RR、820RR、820R | [500RR 官网](https://www.zxmoto.com/products/56.html)、[820RR 官网](https://www.zxmoto.com/products/58.html)，其中 820RR 官方注明 6.2 寸 TFT 和导航投屏。三款均沿用 [CarWithin 张雪 PXC 兼容配置](https://github.com/sageyy/CarWithin/blob/main/README.zh-CN.md#张雪-500rr--820rr--820r-仪表)，820R 未独立确认当前在售状态。 |
| 新大洲本田 | NS150GX 2026 款、NS150LA 2026 款、NS150ES | 官方产品页明确列出投屏功能：[NS150GX](https://www.honda-sundiro.com/product_details/NS150GX_2026_124.html)、[NS150LA](https://www.honda-sundiro.com/product_details/NS150LA_2026_125.html)、[NS150ES](https://www.honda-sundiro.com/product_details/NS150ES_122.html)。依用户提供的协议对应关系接入春风 PXC，RideDeck 实机待测。 |
| 五羊-本田 | NWT150 2026 款 | [官网](https://www.wuyang-honda.com/home/cpzs/ryj/tbj/detail-1832.shtml)注明 TFT 仪表导航。依用户提供的协议对应关系接入春风 PXC，RideDeck 实机待测。未将只有 TFT/蓝牙说明的车型当作已确认投屏车型。 |
| 九号 | N1 90、M3 95C MAX、E300P MK2；通用 4.3 / 5 / 7 寸 | N1 90 是 CarWithin 的 4.3 寸协议参考。厂商公开配置列出 [M3 95C MAX 5 寸 RideyFun 仪表](https://www.ninebot.com/content/segway-ninebot/cn/zh_cn/ninebot/escooter/products/m3-95c-max.html)、[E300P MK2 7 寸 TFT](https://www.ninebot.com/content/segway-ninebot/cn/zh_cn/ninebot/escooter/products/e300p-mk2.html)；两款仅按规格提供候选，未验证这两款的具体投屏协议与 RideDeck 兼容性。 |
| 极核 | AE4 MAX2+ 6.2 寸、SE+ 5 / 5.5 寸、AE2 Pro 5 寸 | 沿用 [CarWithin 公开文档](https://github.com/sageyy/CarWithin/blob/main/README.zh-CN.md)的三个独立输出配置；其中 6.2 寸和 AE2 Pro 有上游单台出画反馈，不等于同系列所有年款均可投屏。 |
| 台铃 | TL-DASH-V2 4.3 寸 | [CarWithin](https://github.com/sageyy/CarWithin/blob/main/README.zh-CN.md#台铃-43-寸)仅确认同款仪表；暂未核实它与[台铃在售车型](https://www.tailg.com.cn/)的一一对应关系，不猜车型。 |

没有匹配型号时，已知协议的仪表可选择对应通用预设；仪表型号不确定时，使用「浏览器」或「仅本机」。升级前手动设置的九号、极核、台铃和 PXC 仪表会转到该车辆的型号字段，自定义仪表地址等输出偏好仍保留；旧实验输出 CarLife / CarLink 不在新菜单中，升级后回到按车辆自动识别。

## CarWithin 车型协议扩展（2026-12-03）

来源：[xmz28/CarWithin 固定提交](https://github.com/xmz28/CarWithin/tree/70c0ed5fde82f9d0710daa40875daf9fc0c05430)。选择「车辆 → 品牌 / 型号」并将输出方式设为「按车辆自动识别」。App 不用一次探测所有协议，只启动当前车型使用的传输。更新前已有的车辆档案与明确选择的浏览器、本机、AirPlay 输出保留。

| 协议 | 车型 / 仪表 | 注意事项 |
| --- | --- | --- |
| 本田 / EasyConn 变体 | NS150LA；NS150GX 2025；NS125LA ABS 2025/2026；赛科龙 RT150E | NS150LA 初始 896×768，近方形；RT150E 初始 480×720，仪表侧目标 24 FPS。NS125LA 只适用于 5 寸 TFT，CBS 普通液晶不适用。NS150GX 2026 不套用 2025 档。 |
| EasyConn / PXC | 春风 700MT、800MT、675SR-R、500SR；贝纳利 TRK 502/702/702X；无极 DS800X/SR150C；升仕 368E/368G/703RR；钱江 SRT550、2026 赛 600RS 竞技版；凯越 800X 2023 旅行版、450RR 高性能版 | 800MT 与 800MT-X 分开。部分固件不提供可供 iPhone 加入的热点。 |
| Yunmo | 凯越 625X；摩托莫里尼 X-Cape 1200 | JPEG 视频，不走春风握手。 |
| ThinkerRide / 凯越 24 款专用 | 凯越 450 Rally、800X、450R 曼岛一代；800X 2024 旅行版 | 先在车辆编辑页扫描并绑定自己的仪表蓝牙；以实际固件选型。 |
| Erya / ITY / 专用 H.264 | 凯越通用仪表、650、450RR 曼岛二代两种固件、800X 硬汉 | 450RR 的 Erya 和 H.264 档不通用；800X 硬汉独立使用 EY 协议。 |
| 首驱 | 4.3 寸 JPEG、5 寸 H.264、5 寸 JPEG、6.2 寸 H.264 | 按仪表固件选，不要只看尺寸。 |
| 极核 / 钱江 | 极核 AE4i Pro+、AE5i Pro；钱江赛 450、骁 650 | 钱江使用 SE+ 衍生的传输与专用探测，不等同于赛 600RS。 |
| ZxMoto | 张雪 500RR 2025 / 2026 两个专用档 | 年款默认网关分别为 192.168.13.1 / 192.168.21.1，旧 500RR PXC 预设未改绑。 |

上游资料记录了 NS125LA ABS、NS150GX 2025 等车型的实车验证，**不等于 RideDeck 已实车验证**。北向 CarPlay 会话先按车型画布启动，PXC 仪表实际协商的尺寸可能不同；竖屏来自仪表规格，不是把横屏强行旋转。实验预设会在型号列表标出。安装后优先验证投屏出画、锁屏持续输出、关闭再打开仪表互联后的重连，以及切回其他车辆后各自的 IP、输出和手把绑定不变。

### 每车的横竖屏与比例

在「车辆管理 → 编辑车辆 → 投屏画面与输出 → 投屏画面」设置。PXC、浏览器、仅本机和 AirPlay 支持手动设置，下次连接时读取该车配置；其他专用协议保留原来的仪表画布。默认「自动」不改变旧车的尺寸或画面方向。

NS150LA 可先尝试「自动方向 + 7:6」（448×384 投屏窗口）。选择竖屏时比例选项反过来显示，比如 4:3 变为 3:4。手动设置让 CarPlay 重新按相应方向排版，并且不会增加原画布的像素预算。不修改仪表协商的媒体尺寸；若比例和仪表投屏窗口不一致，画面仍会等比缩放保留边缘，不会拉伸、裁掉地图或盖住仪表自身的显示区域。
