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
