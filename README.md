# 来自作者为数不多的全手写的介绍

　　FilmDragon 是一步将相机 RAW 转换到不同协议的 HDR JPG/HEIC 的 GUI 小软件，同时加入了 spectrafilm 胶片模拟。也是我作为一个上学从来没好好听 coding 课的人第一次从一个 idea 到看起来工作得还不错，同步到 github 上的小软件。感谢龙的算法，感谢龙、糊和突突的 vibecoding 指导，之前在 opus5.5 上挣扎了五六天做的色彩管线总是有问题，今天用 6.3 Astra 一发入魂，只消耗了 20% 的 Pro100 周额度就蹬出来了。

　　或许色彩管线里还是有处理不够高明的地方，或许还是有疏漏，请多多反馈。

<p align="center">
  <a href="https://github.com/MixroTao/FilmDragon/releases/latest/download/FilmDragon.dmg"><img src="Docs/Images/download.svg" width="130" height="30" alt="下载最新版 FilmDragon DMG"></a>
</p>

![FilmDragon 使用 Kodak Vision3 250D 胶片模拟预览 DNG 照片](Docs/Images/FilmDragon.png)

# FilmDragon

将相机 RAW 转换为 Ultra HDR JPEG、Apple HDR JPEG 或 Apple HDR HEIC。支持单张调色、多选批量导出、原生 EDR 与 SDR 拖动对照，以及自定义照片长边。界面采用 Swift 和 AppKit。运行时使用 Core Image、Metal、Core Graphics、ColorSync、Image I/O 和 Core Animation。

可直接导入佳能 CR2 / CR3、索尼 ARW、尼康 NEF / NRW、富士 RAF、松下 RW2、奥林巴斯 ORF 和 DNG 等格式。具体机型和压缩方式取决于系统 RAW 解码器，可查阅 Apple 的 [macOS 26](https://support.apple.com/zh-cn/122870) 和 [macOS 15](https://support.apple.com/zh-cn/120534) 支持列表。

## 许可

程序采用 [GPL-3.0-only](LICENSE)。三份胶片衍生数据来自 [Andrea Volpato 的 spektrafilm](https://github.com/andreavolpato/spektrafilm)，由 FilmDragon 修改，沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。详见[许可与署名](Docs/Licensing.md)。

## 开始使用

1. 需要 macOS 15 或以上版本和支持 Metal 的 Mac。打开本地 DMG，将 FilmDragon 拖到“应用程序”。从源码安装请先[构建](#构建和验证)。启动后拖入 RAW 或按 ⌘O，可混合导入不同相机的原片。
2. 在 **01** 调整曝光、色温、色调。默认沿用拍摄白平衡和系统基准曝光。**匹配相机预览** 根据每张原片的内嵌预览估计一次全图曝光补偿，显示具体 EV，可单独关闭。没有可靠预览时不补偿。在 macOS 26 及以上，支持的解码器默认开启 **高光恢复**。关闭胶片模拟时，程序还会修正接近饱和的亮斑周围的色环。取消高光恢复可同时关闭这项修正。无胶片时自动应用一次 BT.2100 OOTF。
3. **02** 默认关闭胶片。启用后跳过 RAW 的 OOTF，默认选用 Kodak Vision3 250D 和完整 ACES 2 HDR，峰值 1000 nit。反转片自动绕过 ADX10 和 ACES 输出变换。彩色负片和反转片默认开启 **校正中性灰偏色**，按曝光量补偿各款胶片的灰阶色偏，关闭可查看原始响应。光晕和颗粒各自有开关与强度，默认随胶片启用。**胶片质感** 以 35 mm 长边为 1×。减小画幅长边会同时放大颗粒和光晕，增大画幅则让两者更细。手动设置的颗粒面积、反射半径和强度会保留。
4. 在 **03 → 照片尺寸** 横排按钮中选择 **原图**、**2048**、**3072**、**4096** 或 **自定义**。自定义会点亮长边滑条与像素框，初次选择为 2048 px。可直接键入整数，按回车确认。切回预设再选自定义会恢复本次会话的上次输入。横图按宽、竖图按高等比例缩小，短边四舍五入到至少 1 px，小图保持原尺寸。6000 × 4000 设长边 2048 后会输出 2048 × 1365。右侧显示当前照片的预计尺寸。**增益图缩小倍数** 只控制第二层分辨率。
5. ⌘1、⌘2、⌘3 分别显示 HDR、SDR、左右对照。拖动分割线比较两层，⌘0 在适合画布和 2× 之间切换。预览时按选定格式在内存中编码，再由系统回读 HDR 和 SDR。预览始终按导出尺寸校样。选择原图时从完整分辨率显影，选择缩图时按设定的长边输出。大尺寸照片的调节响应可能稍慢。
6. ⌘E 在只选中一张时导出全部，在多选时只导出选中的照片。⇧⌘E 只导出当前照片。默认写在原片旁。⇧⌘O 指定文件夹，⌘L 查看日志。默认跳过同名文件。取消批量导出时，正在编码的文件会完成写入。

每张照片独立保存本次会话的 RAW 和胶片参数。可用“应用到全部”同步。输出参数对整批生效。应用会记住选定的输出目录，关闭应用后不保留照片列表和调色参数。RAW 原片只读，导出不复制原片 EXIF 或 GPS。

**[胶片 MTF](Docs/FilmMTF.md)** 随胶片默认开启，根据片种和画幅调整细节反差。开启时保留片基反射，替代原来的乳剂散射。关闭后会恢复原来的散射设置。21 款模拟中，16 款参考对应型号的厂商图表，其余 5 款借用相近曲线。

**Silver Push · 高反差黑白** 是 FilmDragon 原创的黑白负片。暗部更深，中间调反差更强，颗粒有粗细两层。喜欢粗粝的质感可以从 **16 mm** 开始。调回 **35 mm** 会收窄光晕，调到 **70 mm** 颗粒会更细。

## 自动文件名

底栏预览当前照片按导出按钮写入的文件名。悬停可查看完整名称。规则为 `原名_胶片或PQ_增益图_输出格式.扩展名`。

| 选择 | 实际文件名示例 |
| --- | --- |
| 无胶片、单通道 Ultra HDR | `FP_01556_PQ_monogainmap_uhdr.jpg` |
| Vision3 250D、RGB Ultra HDR | `FP_01556_Vision3-250D_rgbgainmap_uhdr.jpg` |
| Portra 800 增感一档、Apple JPEG | `FP_01556_Portra-800-Push-1_monogainmap_applehdr.jpg` |
| Silver Push、Apple HEIC | `FP_01556_Silver-Push_monogainmap_applehdr.heic` |
| Provia 100F、Apple HEIC | `FP_01556_Provia-100F_monogainmap_applehdr.heic` |

无胶片统一标记为 `PQ`。这里的标记用于区分显影方式。JPEG 和 HEIC 仍采用 SDR 底图加增益图。Apple 格式自动使用单通道名称。输出尺寸、曝光、白点等数值不写入文件名，单独修改这些参数后再导出到同一目录会触发原有同名保护。同批次内原名和参数均相同的照片写入同一目录时，从第二张开始在原名后追加 `-2`、`-3` 等序号。

## 对照 HDR 亮度

右上角固定显示 HDR 主图的亮度直方图。横轴范围为 −10 至 +6 EV，0 对应 203 nit，橙色标记参考白以上的区间。峰值和超白比例取样于 RGB 最大分量。滚动下方的参数和展开高级输出不会移走直方图。

HDR 漫射白固定为 203 nit，默认文件余量为 1000 ÷ 203 ≈ 4.93×。底栏同时显示屏幕当前的 EDR 余量和文件余量。屏幕余量较小时，macOS 根据图片的增益图信息调整显示。它不改写导出文件。实际屏幕白亮度还会随显示模式、环境和系统亮度变化。

**SDR 色调映射** 默认使用 RCM DRT，白点 120 nit，适应亮度 9 nit。选择 **203 nit · 对齐** 可比较另一张底图。该参数不会重新标定 HDR 主图。它会影响 SDR 显示以及可用余量较小时的 HDR 观感。建议使用同一块屏幕、相同亮度和相近的窗口尺寸对比。

## iPhone 相册和分享

在 **03 → 文件格式** 里可选 Apple HDR HEIC 或 Apple HDR JPEG。两者都由系统从指定的 SDR 底图和 HDR 主图生成单通道增益图，使用 Display P3。系统决定增益编码及分辨率，这两种格式下隐藏了 Ultra HDR 的专用选项。

若照片在 iPhone 相册有 HDR，到小红书选图或编辑页就变暗，可用 `dist/Samples/iPhone` 的同图三种编码做对照。先隔空投送 `Apple.heic` 原文件到相册，选图时先不裁切或加滤镜，再对照 `Apple.jpg` 和 `Ultra-Mono.jpg`。仅凭编辑页的亮度无法判断发布后文件是否还含增益图。

选择 **文件 → 检查 HDR 文件**（⇧⌘I），可同时打开原文件和能取回的分享副本，比较系统识别的增益图类型、通道数、大小、文件余量和解码亮度峰值。若副本没有可识别的增益图且峰值回到 1× 以内，该副本在本机只解码出 SDR。下载副本也可能经过单独转码。

## 输出选项

每次打开应用默认使用 Apple HDR HEIC，搭配系统生成的单通道增益图。照片长边默认 3072 px（3K），小图不放大。批量导出默认最多同时处理 4 张。在 **03 → 文件格式** 可切换到 Apple HDR JPEG 或 Ultra HDR JPEG。需要 RGB 增益图时选择 Ultra HDR JPEG。

| 设置 | 默认 | 其他选择或范围 |
| --- | --- | --- |
| 照片尺寸 | 3072 px（3K） | 原图、2048、4096 px 或自定义长边 1–65535 px，滑条覆盖 256–8192 px |
| 文件格式 | Apple HDR HEIC | Apple HDR JPEG、Ultra HDR JPEG |
| 增益图 | Apple 格式为单通道 | Ultra HDR JPEG 默认 RGB，可选单通道亮度 |
| HDR 显示峰值 | 1000 nit | JPEG 203–10000 nit，HEIC 205–10000 nit，控制完全展开增益所需的显示余量 |
| HEIC 或 JPEG 质量 | 95 | 0–100，Ultra HDR JPEG 同时控制底图和增益图 |
| SDR 底图 | RCM DRT，120 nit | Reinhard、Clip，白点可直接输入正数 |
| RCM 适应亮度 | 9 nit | 0.01–30 nit，只有 RCM DRT 使用 |
| 编码路径 | API-1 | App-0 + API-3 根据已压缩底图计算增益，固定使用 203 nit Reinhard |
| 色彩计算 | LUT | Parametric 解析计算色域转换和 SDR 曲线 |
| BT.2020 到 P3 | ACES 1.3 色域压缩和高光色度保护 | Clip 直接裁切 |
| 增益图缩小倍数 | 1 | 1–128，按最终照片宽高分别整除，至少保留 1 px |
| 增益图伽马 | 1 | 正数，改变增益值的编码分布 |
| 强制 RGB 元数据 | 关 | 打开后为 ISO 写入三组参数 |
| 黑白 SDR、彩色 HDR | 关 | 仅 API-1，自动打开三通道元数据 |
| 并行任务 | 4 | 1–8，大像素照片建议按可用内存调低 |
| 覆盖、详细日志 | 关 | 可单独开启，详细日志记录渲染、底图、增益图和封装耗时 |

单通道模式与强制 RGB、黑白 SDR 互斥。白点和增益伽马输入框接受最高 1,000,000 的正数，建议先用表中默认值。导出从原尺寸重新显影，包括自定义长边时。

[完整曲线审计](Docs/ToneMapping.md) 解释为什么有两处峰值设置、哪些步骤会压高光，以及与参考项目的差异。[验证记录](Docs/Verification.md) 包含实测数值、样片来源和覆盖范围。

## 构建和验证

使用 Xcode 26 或更新版本打开 `FilmDragon.xcodeproj`，选择 FilmDragon 和 My Mac。也可以在仓库根目录执行下列命令。

```sh
Packaging/build.sh
swift run -c release DragonCheck
swift run -c release DragonCheck /path/to/camera.dng /path/to/photo.CR3 /path/to/photo.ARW /path/to/photo.NEF
```

构建脚本输出支持 Apple 芯片和 Intel 的通用应用，校验中英文资源、许可、光谱及 ACES 表格。使用本地临时签名，未经 Apple 公证，其他 Mac 可能在首次打开时拦截。Swift Package 用于独立运行检查，完整的图标、菜单本地化和文件关联由 Xcode 工程打包。检查程序需要 Metal，测试文件写到 `.build/Verification`。应用可离线运行，不需要另外安装 Python、OCIO、libultrahdr 或 Metal 编译工具包。

### 版本与 DMG

- 打包时，Xcode 在签名前移除记录源码和目标文件路径的调试信息。若可执行文件中仍有本机工程路径、用户目录或系统临时目录，脚本会停止打包。
- `Packaging/Info.plist` 中的 `CFBundleShortVersionString` 是发布版本，`CFBundleVersion` 是构建号下限。每次 Xcode 构建应用时分配递增编号。Debug、Release 和同一仓库的工作树共享 `$(git rev-parse --git-common-dir)/FilmDragon/reservations.tsv`。失败的构建也会占号。展开的源码包使用本地 `.build/FilmDragon`。
- `Packaging/build.sh` 在 `dist` 生成 `FilmDragon.app`、`FilmDragon-版本-构建号.dmg` 和同名 `.sha256`。DMG 含应用、Applications 快捷方式、许可声明和对应源码 ZIP。`dist/builds.tsv` 记录每份成功打包的 UTC 时间、版本、构建号、源码提交、文件名和 SHA-256。
- 干净的 Git 工作区会生成本地标签 `v版本-build.构建号`。有 Git 提交者信息时，标签附带 DMG 校验值。工作区有修改时记录 `-dirty`，本地源码包构建记录 `source`。这两种构建不打标签。打包脚本不会上传任何内容。
- 多台机器独立计数。发布前先 `git fetch --tags`，脚本会跳过已取回标签使用的编号。发布时只推送目标分支和对应构建标签。查看历史可使用 `git tag --list 'v*-build.*' --sort=-version:refname`。

## 继续开发

- [应用图标](Docs/Icon.md) 包括 Icon Composer 源文件说明、底图生成记录与预览命令。

- `Sources/FilmDragon` 包含 AppKit 原生窗口、EDR 画布、参数面板和导出队列。[Localizable.xcstrings](Localizable.xcstrings) 采用英文键，已有英文和简体中文。增加语言时在 Xcode 项目中添加本地化后翻译该目录，保留格式占位符。`L`、`fmt` 和 `DragonError` 使用显式键，新增文本要一并登记。
- `Sources/FilmCore` 包含解码、胶片显影、颜色变换和封装。Metal 内核位于 `Shaders.swift` 和 `TextureShaders.swift`。全图曝光、光谱采样、光晕、密度、颗粒、色域、底图、增益与量化运行在 GPU。CPU 负责准备和缓存查找表、统计部分结果、组织编码及文件写入。JPEG 和 HEIC 编解码交给系统。
- `Sources/FilmCore/Tables` 包含离线参考数据、署名和变更记录。胶片数据由 FilmDragon 改编自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，按 [CC BY-SA 4.0](Sources/FilmCore/Tables/SPEKTRAFILM_LICENSE.txt) 提供。数据来源和其他许可见 [NOTICE](Sources/FilmCore/Tables/NOTICE.txt)。输出选项对照 [OwenYou 的参考版本](https://github.com/OwenYou/hdr-tiff-to-uhdr-jpg/tree/ae064afa11e4f764158f374187c49c9680633f7b)。
