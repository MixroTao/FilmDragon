# 镜头校正

## 佳能镜头数据

[CanonLenses.json](../Sources/FilmCore/Tables/CanonLenses.json) 包含 197 组佳能镜头与标定画幅的组合，包括同款镜头的不同画幅以及增距镜组合。其中 191 组有畸变数据，113 组有暗角数据。配置数量不代表可识别的镜头数量。

数据来自 Lensfun 的 [mil-canon.xml](https://github.com/lensfun/lensfun/blob/87f8212fb2378b23f40b02cb9c826894970ebb3a/data/db/mil-canon.xml) 和 [slr-canon.xml](https://github.com/lensfun/lensfun/blob/87f8212fb2378b23f40b02cb9c826894970ebb3a/data/db/slr-canon.xml)。沿用 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)，详见 [NOTICE](../Sources/FilmCore/Tables/NOTICE.txt)。

- 选择 Canon 生产的直线投影、光心居中的 RF、RF-S、EF、EF-S 和 EF-M 配置。保留原名和英文别名，按镜头名称和标定裁切系数排序。
- `distortion` 每行为焦距（毫米）和 PTLens 的 a、b、c。poly3 写为 (0, k1, 0)。同一组中同一焦距的重复标定取第一条。
- `shading` 每行为焦距、光圈和 PA 模型的 k1、k2、k3。每个焦距和光圈组合取最远对焦距离的标定，近摄时结果可能有偏差。
- 从 CR2 或 CR3 的 EXIF 读取镜头、实际焦距、光圈、焦平面分辨率与单位。按原生有效宽度推算画幅，因此机内裁切和导出缩图分别处理。缺少可靠画幅或型号时不猜测。型号匹配忽略品牌前缀、大小写、斜杠及空格，保留代际编号。
- 选择最接近且能覆盖取景范围的标定。焦距和光圈采用分段线性插值，焦距允许 2% 的端点误差。光圈超界取最近端点，缺失时跳过暗角补偿。没有引入 Lensfun 的运行库或 C++ 代码。
