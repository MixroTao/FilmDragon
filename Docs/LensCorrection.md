# 镜头校正

Mac 和 iPhone 都会为支持的照片默认开启「镜头校正」。切换照片时会重新匹配镜头，复制调色只复制开关。Mac 的 Pro 模式还会显示当前来源和可用的分项。

1. 优先查询 [Apple RAW 的镜头校正支持](https://developer.apple.com/documentation/coreimage/cirawfilter/islenscorrectionsupported)。系统支持时由原生解码器控制，Apple 的开关不提供独立的暗角设置。若系统报告已开启且无法切换，Pro 显示「系统管理」，Basic 隐藏开关。此时保留解码器输出，避免重复校正。
2. 系统报告不支持且未开启时，优先读取佳能 CR3 内嵌的畸变曲线。缺少可用曲线时，为 CR3 或 CR2 查找 Lensfun 数据。Pro 模式可以分别操作可用的「畸变校正」和「暗角补偿」。这一路径跳过转换的 DNG，以免重复校正。
3. 两种方式都不可用时保持原图。Basic 隐藏开关，Pro 显示「未匹配」。

### 直接使用 CR3 的畸变曲线

[读取器](../Sources/FilmCore/CanonLensMetadata.swift)在单帧的 CTMD 元数据轨道中查找第 14 类记录。按各自的点数分别检查畸变和周边光量。半径必须递增，畸变映射必须可逆，曲线要覆盖当前画幅。焦平面像素密度和原生画幅决定换算比例，预览缩放和照片方向不影响校正量。

按 [ExifTool 的字段说明](https://exiftool.org/TagNames/Canon.html#LensCorrectionInfo)和 [FlashRaw 对佳能数据的实测](https://github.com/ybouane/flashraw/blob/main/docs/research/lens-corrections.md#canon)，畸变位置单位为 1/175 mm。把倍率除以 16384 得到 c，原片半径 s 对应的目标半径为 s / c(s)。分段线性插值的逆变换可在目标半径上插值 1 / c。检查边界和区间内的节点，必要时等比裁切。Metal 用径向查找表反查原片坐标，只采样一次。界面显示 CR3，另用 Lensfun 补光时会同时标明两种来源。

### 部分 CR3 的暗角由系统处理

即使系统的镜头校正开关不可用，Apple RAW 仍可能在解码时读取周边光量曲线。对于含有效、非平坦的第 14 类周边光量曲线的 CR3，保留 Apple 的暗角处理，跳过 Lensfun 暗角补偿。Pro 里的暗角开关会显示「系统管理」。关闭镜头校正不会撤销解码器已经做过的补偿。

读取器不改写原片。没有这类记录的旧款 CR3 和 CR2 延续原来的匹配规则。

## 显影顺序

测量相机预览曝光时保持原始设置。CR3 和 Lensfun 校正在 RAW 解码后、胶片和显示变换之前，用 Metal 在场景线性空间做一次重采样。预览和导出共用相同的系数和拍摄画幅。

- Lensfun 畸变校正从目标坐标反查原片。按标定画幅半短边归一化半径 r，倍率为 ar³ + br² + cr + (1 − a − b − c)。检查四边和径向极值，必要时略裁画面避免黑边。双三次插值限制在周围四个像素的通道范围内。
- Lensfun 暗角补偿按原片采样坐标到光心的距离计算。用标定画幅半对角线归一化得到 r，透射率为 1 + k₁r² + k₂r⁴ + k₃r⁶。三个通道乘以相同的倒数，增益限制在 1 至 4 倍（最多 +2 EV）。高光恢复判断传感器剪切时扣除该增益。暗部噪声也会被放大。
- 两项都不添加色调曲线。单独开暗角补偿时直接读取对应像素，关闭或未匹配时不分配校正缓冲区。

## 佳能镜头数据

[CanonLenses.json](../Sources/FilmCore/Tables/CanonLenses.json) 包含 197 组佳能镜头与标定画幅的组合，包括同款镜头的不同画幅以及增距镜组合。其中 191 组有畸变数据，113 组有暗角数据。配置数量不代表可识别的镜头数量。

数据来自 Lensfun 的 [mil-canon.xml](https://github.com/lensfun/lensfun/blob/87f8212fb2378b23f40b02cb9c826894970ebb3a/data/db/mil-canon.xml) 和 [slr-canon.xml](https://github.com/lensfun/lensfun/blob/87f8212fb2378b23f40b02cb9c826894970ebb3a/data/db/slr-canon.xml)。沿用 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)，详见 [NOTICE](../Sources/FilmCore/Tables/NOTICE.txt)。

- 选择 Canon 生产的直线投影、光心居中的 RF、RF-S、EF、EF-S 和 EF-M 配置。保留原名和英文别名，按镜头名称和标定裁切系数排序。
- `distortion` 每行为焦距（毫米）和 PTLens 的 a、b、c。poly3 写为 (0, k1, 0)。同一组中同一焦距的重复标定取第一条。
- `shading` 每行为焦距、光圈和 PA 模型的 k1、k2、k3。每个焦距和光圈组合取最远对焦距离的标定，近摄时结果可能有偏差。
- 从 CR2 或 CR3 的 EXIF 读取镜头、实际焦距、光圈、焦平面分辨率与单位。按原生有效宽度推算画幅，因此机内裁切和导出缩图分别处理。缺少可靠画幅或型号时不猜测。型号匹配忽略品牌前缀、大小写、斜杠及空格，保留代际编号。
- 选择最接近且能覆盖取景范围的标定。焦距和光圈采用分段线性插值，焦距允许 2% 的端点误差。光圈超界取最近端点，缺失时跳过暗角补偿。没有引入 Lensfun 的运行库或 C++ 代码。
