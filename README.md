<p align="center">
  <img src="Docs/Images/AppIcon.png" width="96" height="96" alt="FilmDragon">
</p>

# 来自作者为数不多的全手写的介绍

　　FilmDragon 是一步将相机 RAW 转换到不同协议的 HDR JPG/HEIC 的 GUI 小软件，同时加入了 spectrafilm 胶片模拟。也是我作为一个上学从来没好好听 coding 课的人第一次从一个 idea 到看起来工作得还不错，同步到 github 上的小软件。感谢龙的算法，感谢龙、糊和突突的 vibecoding 指导，之前在 opus5.5 上挣扎了五六天做的色彩管线总是有问题，今天用 6.3 Astra 一发入魂，只消耗了 20% 的 Pro100 周额度就蹬出来了。

　　或许色彩管线里还是有处理不够高明的地方，或许还是有疏漏，请多多反馈。

<p align="center">
  <a href="https://github.com/MixroTao/FilmDragon/releases/latest/download/FilmDragon.dmg"><img src="Docs/Images/download.svg" width="130" height="30" alt="下载最新版 FilmDragon DMG"></a>
  <br>
  <a href="Docs/iPhone.md"><strong>iPhone 版 · 下载源码与安装指南</strong></a>
</p>

![FilmDragon 1.10.0 的 Basic 界面，观片器放大酒杯上的气泡，右侧显示 Kodak Vision3 250D 胶片设置](Docs/Images/FilmDragon.png)

# FilmDragon

将相机 RAW 转换为 Ultra HDR JPEG、Apple HDR JPEG 或 Apple HDR HEIC。支持单张调色、多选批量导出、原生 EDR 与 SDR 拖动对照，以及自定义照片长边。Mac 界面采用 Swift 和 AppKit，iPhone 界面采用 Swift 和 UIKit。运行时使用 Core Image、Metal、Core Graphics、ColorSync、Image I/O 和 Core Animation。

可直接导入佳能 CR2 / CR3、索尼 ARW、尼康 NEF / NRW、富士 RAF、松下 RW2、奥林巴斯 ORF 和 DNG 等格式。具体机型和压缩方式取决于系统 RAW 解码器，可查阅 Apple 的 [macOS 26](https://support.apple.com/zh-cn/122870) 和 [macOS 15](https://support.apple.com/zh-cn/120534) 支持列表。

## 许可

程序采用 [GPL-3.0-only](LICENSE)。三份胶片衍生数据来自 [Andrea Volpato 的 spektrafilm](https://github.com/andreavolpato/spektrafilm)，由 FilmDragon 修改，沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。详见[许可与署名](Docs/Licensing.md)。

## iPhone 版

支持 Apple ProRAW、相机 RAW、胶片模拟、HDR / SDR 分屏和批量导出，提供 iPhone Duo 折叠与展开布局。需要 iOS 18 或以上版本。用 Mac 上的 Xcode 打开 [最新发布页](https://github.com/MixroTao/FilmDragon/releases/latest) 的源码工程，选择 `FilmDragon-iOS`，用自己的 Apple 账户签名安装。[查看安装步骤](Docs/iPhone.md)

## Mac 版开始使用

1. 需要 macOS 15 或以上版本和支持 Metal 的 Mac。打开本地 DMG，将 FilmDragon 拖到“应用程序”。从源码安装请先[构建](#构建和验证)。启动后拖入 RAW 或按 ⌘O，可混合导入不同相机的原片。
2. 顶栏默认选中 **Basic**。在 HDR、SDR、分屏对比右侧切换到 **Pro** 可展开调试参数。切换模式保留调色设置。文件名和拍摄参数同排显示，空间不足时每 5 秒轮换一次。
3. 在 **01** 调整曝光、色温、色调。高光、中灰、暗部可分别调整 ±2 EV，默认均为 0。默认启用相机基准曝光与预览曝光匹配。没有可靠预览时只用相机基准。Pro 可独立调试两项增益、高光恢复和显示反差 OOTF。macOS 26 及以上的受支持解码器默认开启高光恢复。无胶片时还会修正亮斑边缘的色环。
4. **02** 默认关闭胶片，Basic 下仍显示灰色的胶片选项。开启后跳过 RAW 的 OOTF，默认选用 Kodak Vision3 250D。胶片菜单依次显示 Fujifilm、Kodak 和 FilmDragon 的 Silver Push，仅在品牌之间加分隔线。每个品牌内，系列按最低标称感光度排序，同系列胶片按感光度从低到高排列。负片采用完整 ACES 2 HDR，默认峰值 1000 nit。反转片绕过 ADX10 和 ACES 输出变换。彩色胶片自动校正中性灰偏色。**胶片质感** 总开关同时控制 MTF、光晕和颗粒。**画幅** 可选 Super8mm、Super16mm、Super35mm、VistaVision（默认）和 IMAX。画幅越小，光晕和颗粒越明显。Pro 可输入自定义画幅长边，独立调整胶片质感、灰阶校正和负片输出。
5. 在 **03 → 照片尺寸** 选择 **原图、2K、3K、4K、自定义**。预设长边分别为 2048、3072、4096 px。只有选中自定义才显示长边滑条与像素框，可以直接键入整数。缩图保持宽高比，小图保持原尺寸。右侧显示预计尺寸。
6. ⌘1、⌘2、⌘3 分别显示 HDR、SDR、左右对照。Basic 和 Pro 共享观片器。默认关闭，点击右下角的圆环或按 Z 开关，开启后跟随指针放大当前预览，初始倍率为 200%。在照片上用触控板双指上滑放大镜框、下滑缩小镜框，捏合或展开调整倍率（100% 至 400%）。macOS 26 及以上使用 Liquid Glass 镜框，旧版系统使用半透明镜框。指针经过分割线或拖动分割线时，镜内连续显示 HDR 和 SDR 两侧。单击右下角的放大镜、双击照片或按 ⌘0，整图依次切换到 100%、200%、适合窗口。100% 时一个预览像素对应一个屏幕物理像素。预览时按选定格式在内存中编码，再由系统回读 HDR 和 SDR。默认按导出尺寸校样。Pro 中关闭校样可用最长 2048 px 的快速预览，颗粒和细节可能与成品不同。导出始终从完整 RAW 显影。
7. 在底部缩略图栏单击一张照片，点击左上角圆圈或按住 ⌘ 点选多张。⇧ 连续选择，⌘A 全选。**导出所选** 和 ⌘E 只导出选中的照片，⇧⌘E 只导出其中当前预览的一张。默认保存到原片旁，⇧⌘O 指定文件夹，从「文件 → 导出记录」或按 ⌘L 查看日志。取消批量导出时，正在编码的文件会完成写入。

每张照片独立保存本次会话的 RAW 和胶片参数。选中照片后按 ⌘C 复制当前照片的调色设置，另选一张或多张后按 ⌘V 粘贴。也可以用“应用到全部”同步。复制内容只在应用内保留，不含文件、输出目录或导出设置。编辑数值时 ⌘C、⌘V 处理选中的文字。输出参数对整批生效。应用会记住选定的输出目录，关闭应用后不保留照片列表和调色参数。RAW 原片只读，导出不复制原片 EXIF 或 GPS。

**[胶片 MTF](Docs/FilmMTF.md)** 随胶片默认开启，根据片种和画幅调整细节反差。保留片基反射，替代原来的乳剂散射。21 款模拟中，16 款参考对应型号的厂商图表，其余 5 款借用相近曲线。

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

无胶片统一标记为 `PQ`。这里的标记用于区分显影方式。JPEG 和 HEIC 仍采用 SDR 底图加增益图。Apple 格式自动使用单通道名称。同一目录已存在同名文件或同批次出现重名时，扩展名前自动追加 `_V2`、`_V3` 等后缀，例如 `FP_01556_PQ_monogainmap_applehdr_V2.heic`。默认保留原文件。Pro 可主动开启覆盖，切回 Basic 模式后自动恢复版本编号。

## 对照 HDR 亮度

右上角固定显示 HDR 主图的亮度直方图。横轴范围为 −10 至 +6 EV，0 对应 203 nit，橙色标记参考白以上的区间。峰值和超白比例取样于 RGB 最大分量。滚动下方的参数不会移走直方图。

HDR 漫射白固定为 203 nit，默认文件余量为 1000 ÷ 203 ≈ 4.93×。Basic 底栏仅显示所选输出格式和预览分辨率。Pro 还显示处理路径、漫射白、屏幕当前的 EDR 余量和文件余量。屏幕余量较小时，macOS 根据图片的增益图信息调整显示。它不改写导出文件。实际屏幕白亮度还会随显示模式、环境和系统亮度变化。

**SDR 色调映射** 默认使用 RCM DRT，白点 120 nit，适应亮度 9 nit。点击适应亮度右侧的重置按钮可单独恢复到 9 nit。在 Pro 选择 **203 nit · 对齐** 可比较另一张底图。该参数不会重新标定 HDR 主图。它会影响 SDR 显示以及可用余量较小时的 HDR 观感。建议使用同一块屏幕、相同亮度和相近的窗口尺寸对比。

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
| HEIC / JPEG 质量 | 95 | 0–100，HEIC 质量在 Pro 调整，两种质量分别记忆 |
| SDR 映射白点 | 120 nit | Pro 可选择 203 nit 或直接输入正数 |
| SDR 适应亮度 | 9 nit | RCM DRT 中间亮度锚点，输入范围 0.01–30 nit，公式下限 0.1 nit |

默认使用 1000 nit HDR 文件峰值、RCM DRT 底图、LUT 和 ACES 1.3 色域压缩。Pro 可切换 SDR 曲线、解析计算和 P3 色域处理，并调节并行数、开启计时日志。Ultra HDR JPEG 还可选择编码路径、增益图缩小倍数与伽马，以及适用的 RGB 元数据和黑白底图选项。

[完整曲线审计](Docs/ToneMapping.md) 解释为什么有两处峰值设置、哪些步骤会压高光，以及与参考项目的差异。[验证记录](Docs/Verification.md) 包含实测数值、样片来源和覆盖范围。

## 构建和验证

使用 Xcode 26 或更新版本打开 `FilmDragon.xcodeproj`，选择 FilmDragon 和 My Mac。也可以在仓库根目录执行下列命令。

```sh
Packaging/build.sh
swift test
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
