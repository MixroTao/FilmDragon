# 从相机 RAW 到 HDR JPEG 和 HEIC 的曲线审计

**判断基准**　系统解码和白平衡之后，曝光增加 1 EV 应使进入显影或 OOTF 之前的线性值翻倍。无胶片时默认只做一次场景光到显示光的变换。开启负片时保留胶片的特性曲线，并按已选方案使用一次完整 ACES 2 HDR 输出变换。反转片直接读取正像透射色。SDR 底图单独生成，修改 SDR 设置不应改变压缩前的 HDR 主图。

## 三条路径

| 选择 | 显影后到 BT.2020 的步骤 | 高光如何变化 |
| --- | --- | --- |
| 关闭胶片，默认 | 相机线性 BT.2020 → 曝光增益 → BT.2100 PQ OOTF | 以 203 nit 漫射白为锚增强反差，高光继续上升 |
| 测试程序关闭胶片和 OOTF | 相机线性 BT.2020 → 曝光增益 | 保留线性响应，供对照 |
| 负片，默认完整 ACES 2 | 光谱曝光 → 底片密度 → APD → 浮点 ADX10 → ACES2065-1 → ACES 2 HDR → BT.2020 PQ | 胶片有趾部和肩部，ADX 解码估计场景曝光，ACES 再做一次显示映射 |
| 负片，选择线性 BT.2020 | 同上至 ACES2065-1 → 线性色适应和矩阵变换 | 保留胶片响应和 ADX 解码，跳过 ACES 显示肩部 |
| 反转片 | 光谱曝光 → 正片密度 → D50 透射扫描 → 线性 BT.2020 | 仅胶片自身的响应，灯箱亮度为线性倍率 |

之后统一转到 P3 D65。若需缩小，只对线性 HDR 主图缩放一次。再由同一张主图计算 SDR 底图和增益图。BT.2020 PQ 是负片完整路径的中间信号。最终文件都含 SDR 底图和辅助增益图。

## 01　RAW 和相机增益

- [Renderer.swift](../Sources/FilmCore/Renderer.swift) 直接请求 `CIRAWFilter` 输出。`boostAmount`、`boostShadowAmount`、`shadowBias`、`extendedDynamicRangeAmount` 设为 0。支持时把 `localToneMapAmount` 和 `contrastAmount` 也设为 0，关闭系统 RAW 色域映射。没有二次阴影提升、额外高光压缩或相机 JPEG 风格曲线。Apple 的去马赛克、校正与相机配置文件仍由系统实现，不能逐项审计其内部处理。
- 保留系统解码器的相机基准曝光，可在 RAW 选项取消。它可能与 DNG 的 BaselineExposure 标签略有差异，程序不会再叠加该标签或拍摄时的曝光补偿。色温和色调写入 RAW 解码器。默认保持拍摄值。高光恢复仅在系统和机型支持时可控，重建已饱和通道可能改变局部颜色。所有通道都已饱和时，无法还原缺失的纹理。
- Core Image 以扩展线性 BT.2020 运算，浮点输出关闭钳位。`extendedDynamicRangeAmount = 0` 关闭 RAW 的额外增强，浮点像素仍允许超过 1。[Apple 的 HDR 图像说明](https://developer.apple.com/videos/play/wwdc2023/10181/) 可用于理解扩展亮度、显示余量和处理空间。
- 约定线性 1.0 对应 HDR 参考白 203 nit。它为相对亮度提供统一标尺，无法由一张 RAW 原片反推出拍摄现场的绝对亮度。

### 匹配相机预览

默认读取原片内嵌预览，在相同位置比较预览与按拍摄白平衡、系统基准曝光解码的缩小 RAW。两者都转换到线性 BT.2020。排除深暗、过亮和强彩色样本后，用参考 OOTF 的反函数从预览亮度估计场景曝光，取各位置曝光差的中位数，限于 ±2 EV。无内嵌预览、宽高比不符、有效样本不足 1% 或曝光差四分位距达到 1 EV 时不补偿。测光只生成一个数值，不将预览的色彩、曲线或像素写入主图。

匹配值与手动曝光合并，在线性场景中只乘一次 `2^(匹配 EV + 手动 EV)`。匹配开关和相机基准开关相互独立。换胶片、改白平衡、切换导出尺寸都不会重新决定目标亮度。开启胶片时沿用相同的曝光起点，保留胶片本身的明暗差异。

### 无胶片的显示反差

默认按 [ITU-R BT.2100-3 表 4](https://www.itu.int/dms_pubrec/itu-r/rec/bt/R-REC-BT.2100-3-202502-I%21%21PDF-E.pdf#page=6) 在 BT.2020 各通道上执行一次参考 PQ OOTF。先反算 203 nit 所对应的场景输入约 0.030731，再乘曝光后的场景值并限制在 0 到 1。按标准分段函数得到显示光，除以 203 作为后续线性处理的输入。该步骤会改变反差和彩色像素的通道比例，不添加额外高光肩部。约 32.54 倍场景参考白处达到 10000 nit 边界。

以中性输入为例，0.18 从线性模式的 36.54 nit 变为约 25.70 nit，1 仍为 203 nit，2 和 4 分别约为 450 和 983 nit。应用界面隐藏此开关，无胶片时自动开启。所有胶片路径都跳过这一步，包括关闭 ACES 输出变换的负片。

### 高饱和光源

相机矩阵和白平衡可能让线性 BT.2020 的一个通道为负。直接逐通道裁切会改变通道比例。进入 OOTF 或光谱采样前，先在等亮度平面上收回极端颜色。设亮度为 Y，距离为 Y 减最小通道。距离未超过 0.78 Y 时保持原值，超出时将超额 x 压缩到 `0.22 Y × x / (0.22 Y + x)`，三个通道按同一比例向等亮度中性灰靠拢。这样可避免多种颜色在光谱表边缘取到相同坐标。

胶片路径在场景 Y 大于 2 时，还会按 `0.8 v² / (v² + 36)` 向等亮度中性灰混合，v 为 Y 超过 2 的部分。这能减轻已饱和的灯芯在胶片肩部出现的异色边缘。光晕、颗粒开关的各种组合都复用同一个光谱入口。以上操作保留输入 Y，后续非线性的胶片显影或 OOTF 可能使彩色区域的最终亮度产生差异。这里的参数是 FilmDragon 的选择，不属于 Spektrafilm 或 ACES 标准。

## 02　胶片、ADX 和 ACES

### 光谱与显影

核查的 [Spektrafilm 管线](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/runtime/pipeline.py) 有 `CMY_FILM` 底片密度输出节点和[胶片扫描阶段](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/runtime/stages/scanning.py)。在所查版本中未找到直接命名为 ADX10 的输出。FilmDragon 据此实现了独立的底片密度到 ADX10 转换，不能保证与其他分支、插件或真实扫描仪逐像素一致。

[Film.swift](../Sources/FilmCore/Film.swift) 与 [Metal 内核](../Sources/FilmCore/Shaders.swift) 使用 16 种负片和 4 种反转片。由 CAT16 将 D65 输入适配到胶片参考照明，用 Hanatos 2025 光谱数据和各胶片感光曲线生成 192² 采样表。每个像素按色度做 Mitchell 双三次插值，再乘回亮度。该过程从三刺激值估计光谱，无法区分同色异谱的光源。

胶片的 256 点密度曲线包含趾部和肩部。DIR 层间抑制先估计显影量，按层间影响修正有效曝光，最后读取经过反校准的特性曲线。两次密度采样共同计算一次显影，前一次用于估计抑制量。超出测量范围会停在曲线端点。没有相纸、二次印片、自动曝光、扫描仪自动黑白场或扫描对比度。扫描由 380–780 nm 共 81 个波段积分，在 49³ 密度表中插值。

### 中性灰校正

所有胶片默认开启 **校正中性灰偏色**。每款胶片从光谱表的 18.4% 灰响应出发，按不同曝光模拟 DIR 显影和扫描，计算各通道增益。负片在 ADX10 解码后的 ACES2065-1 中校正，反转片在线性 BT.2020 中校正。负片以原有中灰平衡后的灰阶亮度为基准，反转片以透射扫描的亮度为基准。没有增加亮度映射或高光肩部。后续 ACES 显示变换会随颜色变化而略微改变显示亮度。

Metal 根据白平衡和 EV 调整后的场景亮度插值查表。校正值由胶片特性决定，与照片的平均颜色无关。光晕与颗粒不参与查表定位，因此彩色反射和颗粒起伏会保留。关闭校正可以保留胶片扫描本身的偏色。

### 光晕和颗粒

两项只随胶片生效，均可单独关闭。它们改变局部曝光和色彩纹理，不增加全图亮度映射。处理顺序为光谱曝光 → 散射和反射 → DIR 与显影 → 颗粒 → 扫描。两个效果都在最终缩图前计算。

- **光晕** 参考 Spektrafilm 的[扩散模型](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/model/diffusion.py)。乳剂内按通道计算散射核心和长尾。片基反射按胶片防光晕层选取比例，电影胶片以 50 µm、静态胶片以 65 µm 为基础半径。三次反射按 4∶2∶1 混合并归一，避免均匀画面整体提亮。额外高光增强关闭。调低反射强度仍保留独立的乳剂散射，关闭光晕开关可同时停用两者。
- **颗粒** 参考[颗粒模型](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/model/grain.py) 和每种胶片的分层密度数据。青、品红、黄各三层。每个通道按三层的比例分配实测染料总密度，减少开启颗粒后的颜色漂移。按密度和画幅估算粒子数，再模拟染料云扩散及微观结构。同一尺寸和参数下随机场固定。画幅长边默认 35 mm，颗粒面积默认 0.2 µm²。
- [Metal 实现](../Sources/FilmCore/TextureShaders.swift) 和[空间滤波](../Sources/FilmCore/FilmTexture.swift) 使用有限半径可分离卷积、半精度中间图、分层密度查表和大计数下的正态近似。随机序列与参考项目不同，无法逐像素复现其噪声。

### 负片

1. 按 [SMPTE ST 2065-2](https://pub.smpte.org/latest/st2065-2/st2065-2-2020.pdf) 的 APD 光谱权重计入片基透射率并扣除最小密度。按 [ST 2065-3](https://pub.smpte.org/pub/st2065-3/st2065-3-2020.pdf) 计算 `95 + 500 × (1, 0.92, 0.95) × 相对 APD`。
2. 应用关闭严格 10 位量化，界面隐藏该开关。显影保留浮点码值，包括大于 1023 的部分，避免过早截断浓密底片的高光层次。程序没有生成中间 DPX 文件。
3. 使用 [Academy ADX 解码](https://github.com/AcademySoftwareFoundation/OpenColorIO/blob/main/src/OpenColorIO/transforms/builtins/ACES.cpp) 的密度矩阵、分段对数关系和解对数变换返回 ACES2065-1。这一步是非线性曝光估计，包含暗部趾部补偿。真实胶片的响应与模型有差异。在这里应用所选的中性灰校正。
4. 按用户选择，默认开启 [ACES 2 HDR 输出变换](https://docs.acescentral.com/system-components/output-transforms/technical-details/tone-mapping/)，含亮度、彩度和色域处理。按 500、1000、2000、4000 nit 分别从 OpenColorIO 2.5.2 的 ACES 2 REC2020 输出及 Rec.2100 PQ 显示变换采样 65³ 表。输入地址为 `log2(1 + 1024 × AP0) / 18`，负值和超过表范围的值会截到边界。四面体插值存在近似误差，表的对数地址不再作用于输出。选择线性 BT.2020 可单独去掉这一步的显示映射。

### 反转片

直接按 D50 和 CIE 1931 2° 观察者积分透射光，适配到 D65，转到线性 BT.2020。灯箱默认 500 nit，倍率为 `灯箱亮度 / 203`。自动绕开 ADX10 和整个 ACES 2 输出变换。后续导出阶段仍可选用 ACES 1.3 色域压缩。

## 03　色域、尺寸与编码

- [ST 2084 PQ](../Sources/FilmCore/Color.swift) 只负责亮度和码值之间的传递。默认模式以 PQ 寻址 97³ 色域表，接 65³ SDR 表。完整 ACES 输出的 PQ 可直接寻址。解析模式在需要时解码 PQ，线性输入保持线性，不做多余的往返转换。
- BT.2020 → P3 D65 默认在 AP1 中做 ACES 1.3 Reference Gamut Compression，再经矩阵进入 P3。在线性 P3 中使用 0.90 Y 的软边界处理残余负值。对高饱和亮色，额外混入等亮度灰，比例为 `0.46 × smoothstep(0.35, 0.90, S) × Y / (Y + 0.5)`，S 为 1 减去最小通道与最大通道之比。此项为应用自有的色彩处理，保持 P3 亮度和色相方向，LUT 和解析模式使用相同公式。选择 Clip 可改为直接矩阵和裁切，前面的 RAW 和胶片处理仍保留。色域压缩会改变高饱和颜色及部分亮度，尤其是霓虹光源，中性灰不加肩部。负分量和超过 10000 nit 的分量在信号边界会裁切。
- 缩小照片使用 [Core Image Lanczos](https://developer.apple.com/documentation/coreimage/cilanczosscaletransform)，位于胶片显影和 P3 转换之后、SDR 映射之前。计算使用扩展线性光，边缘延展。核函数在高反差边缘可能产生轻微过冲，只约束到信号边界。原尺寸和小于目标的照片直接跳过。增益图降采样另行控制。
- **SDR 白点** 决定底图的亮度。**ACES 峰值** 改变负片的显示映射。**HDR 显示峰值** 设定解码器何时展开全部增益，采用 `log2(峰值 / 203)`，在 203 nit 端点保留极小正值，避免分母为零。该参数不把 HDR 主图截到所填峰值。选择 RCM DRT 时它也会影响 SDR 的亮度曲线。

### SDR 独立支路

对照 [参考项目的 color.py](https://github.com/OwenYou/hdr-tiff-to-uhdr-jpg/blob/ae064afa11e4f764158f374187c49c9680633f7b/color.py)，以最大 RGB 分量求亮度比例，按同一倍率缩放三个通道。设 `x = max(R,G,B) × 203 / 白点`。

| 模式 | 处理 | 影响 |
| --- | --- | --- |
| Reinhard | `h = 10000 / 白点`，`y = x × (1 + x/h²) / (1 + x)` | 默认白点 120 nit，缓和 SDR 高光 |
| Clip | `y = min(1, x)` | 直接限定 SDR 白点以上的亮度，亮区层次减少 |
| RCM DRT | 以黑点、适应亮度和峰值为锚的有理曲线 | 适应亮度默认 9 nit，当输入峰值不高于 SDR 白点时改用 Clip |
| App-0 + API-3 | 固定 203 nit 的 Reinhard，先压缩并解码底图 | 忽略 API-1 的底图曲线和白点选择。底图只做一次映射 |

单通道增益先限制缩放系数，尽量保留色相。黑白底图按参考项目的 BT.709 亮度系数在 P3 线性数值上去色。Ultra HDR JPEG 以 γ 2.2 编码并写入对应的 P3 D65 ICC。这里的 γ 2.2 是 SDR 文件编码，与增益图伽马和 HDR 主图无关。

### Ultra HDR JPEG

[增益图](https://developer.android.com/media/platform/hdr-image-format) 基于最终线性 HDR 与线性化底图计算。API-1 用未压缩 8 位底图，API-3 使用解码后的 JPEG。缩小增益图时先在线性域对两层按同一块求平均，再取比值。RGB 按通道计算，单通道按 P3 亮度计算。增益图采用 `log2((HDR + ε) / (SDR + ε))`，两端偏移均为 1/1024，限制在 −14.3 至 +15.6 档。伽马决定量化分布，随文件写入，解码时还原。

[封装器](../Sources/FilmCore/Container.swift) 同时写入 MPF、ISO 21496-1 和 Adobe hdrgm / Google Container XMP。采用参考项目的功能选项和流程。具体实现使用 Apple JPEG 编码器、浮点 HDR、独立的增益偏移、边缘平均和 Swift 封装。API 名称表示对应的工作流程，应用未链接参考项目的动态库。JPEG 有损压缩、色度子采样、增益分辨率和通道数都会影响解码后的 HDR，特别是接近黑色的饱和彩色边缘。

### Apple HDR JPEG 与 HEIC

[编码器](../Sources/FilmCore/JPEG.swift) 将已映射的 SDR 底图和浮点 HDR 主图分别交给 Core Image，显式指定 `.hdrImage`、`.hdrGainMapAsRGB = false` 和 HDR 余量。系统转换为 Display P3 并生成单通道增益图，不请求系统另做一遍 SDR 映射。写出前检查辅助图和 HDR 回读，失败时报告错误。系统负责增益范围、分辨率和封装，不保证附带与 Ultra HDR JPEG 相同的 XMP。

### 预览和系统适配

旧版把完全展开的线性主图直接交给禁用色调适配的 EDR 图层。屏幕余量不足时，亮区可能比系统显示增益图时更亮，或出现截白。新版按实际输出设置在内存里编码，由 Image I/O 分别回读 HDR 和 SDR。HDR 保留图片专属的亮度适配元数据。[画布](../Sources/FilmDragon/Canvas.swift) 以浮点 EDR 图层和 `toneMapMode = .ifSupported` 交给 macOS 按当前屏幕余量显示。SDR 直接显示解码底图。详见 [Apple Adaptive HDR](https://developer.apple.com/videos/play/wwdc2024/10177/)。

默认 1000 nit 对应文件余量约 4.93×。HDR 漫射白固定为 203 nit，SDR 映射白点可选 120 或 203 nit，也能自定义。修改 SDR 白点会改变底图和相应的增益，可能影响余量不足时的显示。HDR 主图保持不变。预览不再手动乘亮度倍率，显示适配也不会写回成品。预览始终按导出尺寸校样，与导出使用相同的 RAW 解码尺寸、胶片处理和缩图步骤。
