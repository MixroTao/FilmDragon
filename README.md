<p align="center">
  <img src="Docs/Images/AppIcon.png" width="96" height="96" alt="FilmDragon">
</p>

# 来自作者为数不多的全手写的介绍

　　FilmDragon 是一步将相机 RAW 转换到不同协议的 HDR JPG/HEIC 的 GUI 小软件，同时加入了 spectrafilm 胶片模拟。也是我作为一个上学从来没好好听 coding 课的人第一次从一个 idea 到看起来工作得还不错，同步到 github 上的小软件。感谢龙的算法，感谢龙、糊和突突的 vibecoding 指导，之前在 opus5.5 上挣扎了五六天做的色彩管线总是有问题，今天用 6.3 Astra 一发入魂，只消耗了 20% 的 Pro100 周额度就蹬出来了。

　　欢迎在 [Issues](https://github.com/MixroTao/FilmDragon/issues) 里反馈 BUG。

<p align="center">
  <a href="https://github.com/MixroTao/FilmDragon/releases/latest/download/FilmDragon.dmg"><img src="Docs/Images/download.svg" width="134" height="32" alt="下载 Mac 版 DMG"></a>
  &nbsp;
  <a href="Docs/iPhone.md"><img src="Docs/Images/iphone.svg" width="134" height="32" alt="iPhone 安装指南"></a>
</p>

![在 FilmDragon 里用观片器看酒杯上的气泡](Docs/Images/FilmDragon.png)

## 安装

- **Mac**　打开 DMG，把 FilmDragon 拖入「应用程序」。需要 macOS 15 或更新版本，支持 Apple 芯片和 Intel。1.13.0 使用本地临时签名，尚未通过 Apple 公证。也可下载 [1.12.0 公证版](https://github.com/MixroTao/FilmDragon/releases/download/v1.12.0-build.33-notarized/FilmDragon.dmg)。
- **iPhone**　用 Mac 上的 Xcode [编译安装](Docs/iPhone.md)。需要 iOS 18 或更新版本，也可以让 DSH、Codex 之类的一键帮你安装。

## 从 RAW 到 HDR

1. **导入**　把相机 RAW 拖进 Mac 窗口，或在 iPhone 上点 **＋**，从相册或文件里选一张 RAW。支持 Apple ProRAW、DNG、富士 RAF、佳能 CR3、索尼 ARW、尼康 NEF 等格式。具体机型和压缩方式取决于系统的 RAW 解码支持。
2. **调色**　调整曝光和白平衡，选一款喜欢的胶片。匹配到镜头时会自动开启[镜头校正](Docs/LensCorrection.md)，Mac 的 Pro 模式可单独开关佳能 Lensfun 配置的畸变校正和暗角补偿。
3. **导出**　勾选照片，点「导出」。默认导出 3K 的 Apple HDR HEIC，也可以选 Apple HDR JPEG 或 Ultra HDR JPEG。

适马 FP2 默认优先用 `8.dng`。想看看解码器对高光和肤色的影响，可以在 Mac 的 **Pro → 基础调整 → RAW 解码器** 里切换。选「自动」恢复该相机的默认设置。

## Mac 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 批量套用调色 | 调好一张按 ⌘C，选中其他照片按 ⌘V |
| 切换 HDR、SDR、分屏 | ⌘1、⌘2、⌘3 |
| 打开观片器看细节 | Z |
| 导出选中的照片 | ⌘E |

[开发与构建](Docs/Development.md) · [HDR 和色调映射](Docs/ToneMapping.md) · [胶片 MTF](Docs/FilmMTF.md) · [测试记录](Docs/Verification.md)

## 许可与致谢

FilmDragon 采用 [GPL-3.0-only](LICENSE)。胶片数据改编自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。Ultra HDR 导出参考了 OwenYou 的 [hdr-tiff-to-uhdr-jpg](https://github.com/OwenYou/hdr-tiff-to-uhdr-jpg)。[完整署名](Docs/Licensing.md)
