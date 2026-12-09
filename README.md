# RideDeck

**RideDeck 是一款面向 iPhone 的摩托骑行仪表和记录 App。** 骑行时看实时数据和地图，骑完可以回放轨迹、查看数据、分享线路。手机可以单独使用，也能把 CarPlay 画面投到兼容的摩托仪表。

## 下载与安装

前往 [GitHub Releases](https://github.com/sageyy/RideDeck/releases/latest) 下载最新版。支持 **iOS 16 及以上**，提供的是**未签名 IPA**，需要自行签名后安装。

**只用骑行记录，不需要配件身份。** 现在的安装包默认内置一套 MFi 身份（`certificate.p7b`、`leaf.cer`、`private.x963`），启动即可使用，不需要再导入。也可以导入你有权使用的身份覆盖内置身份：在「设置 → 关于与诊断 → 导入 MFi 身份 → 选择文件」一次选齐三份文件，App 验证后存入本机钥匙串并优先使用，不删除选中的原文件。如果系统点“打开”没反应，取消选择，在「文件 → 我的 iPhone → RideDeck → IdentityImport」放齐三份文件，再点「从 IdentityImport 导入」。不想再用自定义身份时，在同一页点「恢复 App 内置身份」即可清除钥匙串中的自定义身份，回到 App 内置身份。仪表投屏兼容性取决于车型、年款与固件。

- **旧版（如 v1.0.2）：** 在「文件 → 浏览 → 我的 iPhone → RideDeck」下建 `IdentityImport`，把三份文件直接放在其中，再点「导入 MFi 身份」。检查完整文件名，避免 `certificate.p7b.p7b` 等重复扩展名。旧版失败时可能已移除暂存的 `private.x963`，请从原始来源重新复制三份文件。

<details>
<summary>开发者：在本机生成个人测试包</summary>

把自己有权使用的三份身份文件放到仓库根目录的 `MFi/`（该目录已被 `.gitignore` 忽略），从 [GitHub Actions](https://github.com/sageyy/RideDeck/actions/workflows/ios-build.yml) 下载 `ridedeck-build`，解出 `RideDeck-unsigned.ipa`。在仓库根目录运行：

```powershell
python Tools/make_personal_ipa.py 路径/到/RideDeck-unsigned.ipa
```

输出在 `build/private/RideDeck-personal-unsigned.ipa`，其中的默认身份会被你的文件覆盖。可用全能签等工具签名安装；签名不会提供配件身份。这个测试包含私钥，仅供自己测试，不要提交、分享或上传到 Actions / Releases。

</details>

## 主要功能

### 骑行时，地图和数据一起看

- 骑行专注模式实时显示速度、倾角、G 值、海拔和用时，地图同步绘制骑行轨迹。
- 可以在地图与 CarPlay 画面之间切换，不中断骑行记录。地图底图暂不可用时，仍可查看已记录的离线轨迹。
- 支持常见的手机安装方向，也可以停车后按实际支架角度校准倾角。

### 骑完后，回看并分享路线

- 在地图上回放轨迹，滑动速度和海拔曲线，查看所指位置的数值。骑行报告包括里程、最高速度、左右最大倾角、累计爬升与下降等数据。
- 可以分享**带地图和骑行数据的图片**，也能导出 **GPX**，供支持 GPX 的导航或轨迹 App 导入。分享前可隐藏起终点附近的轨迹。
- 骑行中自动保存草稿，意外退出后可继续记录或保存已骑部分。

### 每辆车，保留自己的设置

- 按车辆保存仪表 Wi-Fi、蓝牙、投屏和按键设置。切换车辆时，不用重新配置。
- 兼容车型可按型号选择投屏协议，也支持浏览器、仅本机和 AirPlay。部分输出支持为每辆车选择横屏、竖屏和画面比例。见[车型与仪表适配清单](docs/vehicle-projection-models.md)。
- 支持虚拟仪表的输出可在「车辆管理 → 编辑车辆 → 投屏画面与输出 → 仪表显示」选皮肤。红蓝导航在中间以柔边等比显示实时 CarPlay 画面。打开 CarPlay 地图后，可用该皮肤的「地图窗口」收起横屏侧栏（默认 10%），或选择「完整画面」恢复侧栏。每款皮肤可单独预览、替换读数或恢复默认，也可选择显示手机本地时间（24 小时制）。天气仅显示首页的同地区近期缓存，不启动新的定位或网络任务。
- 竞速双翼使用连贯的红蓝折线外框和切面底板。蓝条随车速从零填充，红条随右侧的量化读数变化。底部有三块可替换读数。「仪表最大速度」默认 330 km/h，可为每辆车在 30–450 km/h 内设定满刻度，不限制实际车速。打开此皮肤设置的「显示中央地图」即可在仪表中央显示现有 CarPlay 画面；横屏、近方屏和竖屏会自动调整布局。
- 「爱车」页可查看今日最高速度、最大倾角和累计里程，也能按车记录加油、充电和保养。

## 支持开发

在「我的 → 请我喝杯咖啡」可选择支付宝或微信。点击「打开支付宝」会打开支付宝收钱码链接；微信收款码可直接扫码，也可保存到相册后在微信「扫一扫」中识别。RideDeck 不发起扣款。

## 开发来源与许可

RideDeck 基于 [CarWithin](https://github.com/sageyy/CarWithin) 的 CarPlay 核心开发，部分摩托仪表适配移植自 [xmz28/CarWithin](https://github.com/xmz28/CarWithin)。项目采用 **AGPL-3.0** 许可，详见 [LICENSE](LICENSE)、[来源与版权说明](NOTICE.md)和[第三方声明](THIRD_PARTY_NOTICES.txt)。
