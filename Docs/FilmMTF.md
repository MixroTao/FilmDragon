# 胶片 MTF

胶片质感总开关控制 MTF、光晕和颗粒，关闭时保留各项参数与胶片色彩。可在 Pro 中单独关闭光晕和颗粒，再调整画幅，放大观察织物细纹、发丝或灯牌边缘的反差变化。

| 画幅 | 参考片窗（毫米） | 用于计算的长边 |
| --- | --- | --- |
| Super8mm | 5.79 × 4.01，普通片窗 | 5.79 mm |
| Super16mm | 12.42 × 7.44 | 12.42 mm |
| Super35mm | 24.90 × 18.70，4 孔 | 24.90 mm |
| VistaVision（默认） | 37.72 × 24.92，横走 8 孔 | 37.72 mm |
| IMAX | 70.41 × 52.63，横走 15 孔 | 70.41 mm |

前三档采用 [Kodak 画幅指南](https://www.kodak.com/content/products-brochures/Film/Film-Format-Choices-Infographic.pdf#page=2)的拍摄面积。两个横走片窗采用 [American Cinematographer Manual](https://www.gouastudio.com/amcinman.pdf#page=58) 的摄影机片窗尺寸。实际片窗因机型而异。画幅按照片长边换算物理尺度，不裁切照片。Pro 可以输入自定义长边，包括上一版 Full Frame 的 36 mm。

调制传递函数（MTF）描述不同尺度的明暗条纹经过胶片后还能保留多少反差。横轴是每毫米的周期数，一对明暗条纹算一个周期。纵轴是反差响应。100% 表示该频率的反差保持不变，超过 100% 表示局部反差增强。整片均匀的灰或白对应零频率，增益固定为 1。

## 原厂图表和取值

下表是 FilmDragon 采用的近似值。按原图的对数坐标读取矢量曲线或放大的栅格曲线，保留整数百分比。对于分列 R、G、B 的图，按线性 P3 亮度权重约 0.229、0.692、0.079 合成一条曲线，三个输出通道共用，避免中性轮廓出现彩边。只有一条曲线的型号直接参考该线。没有使用光谱感光度、颗粒度或特性曲线替代 MTF。

| 胶片 | 20 周期/mm | 40 周期/mm | 80 周期/mm | 数据表 |
| --- | ---: | ---: | ---: | --- |
| VISION3 50D | 85% | 47% | 17% | [5203 / 7203，第 3 页](https://www.kodak.com/content/products-brochures/motion-picture/KODAK-VISION3-50D-5203-7203-technical-information.pdf#page=3) |
| VISION3 200T | 100% | 64% | 32% | [5213 / 7213，第 3 页](https://www.kodak.com/content/products-brochures/motion-picture/KODAK-VISION3-200T-5213-7213-technical-information.pdf#page=3) |
| VISION3 250D | 91% | 58% | 32% | [5207 / 7207，第 3 页](https://www.kodak.com/content/products-brochures/motion-picture/KODAK-VISION3-250D-5207-7207-technical-information.pdf#page=3) |
| VISION3 500T | 98% | 64% | 31% | [5219 / 7219，第 3 页](https://www.kodak.com/content/products-brochures/motion-picture/KODAK-VISION3-5219-7219-technical-information.pdf#page=3) |
| VERITA 200D | 83% | 51% | 16% | [5206 / 7206，第 3 页](https://www.kodak.com/content/pdfs/motion/KODAK-VERITA-200D-5206-7206-technical-information.pdf#page=3) |
| Portra 160 | 106% | 69% | 35% | [E-4051，第 4 页](https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/e4051_Portra_160.pdf#page=4) |
| Portra 400 | 106% | 69% | 35% | [E-4050，第 4 页](https://kodakprofessional.com/sites/default/files/2025-07/e4050.pdf#page=4) |
| Portra 800 | 104% | 65% | 31% | [E-4040，第 5 页](https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/e4040_portra_800.pdf#page=5) |
| Ektar 100 | 105% | 61% | 25% | [E-4046，第 4 页](https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/e4046_ektar_100.pdf#page=4) |
| Ektachrome E100 | 78% | 44% | 17% | [E-4000，第 3 页](https://kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/e4000_ektachrome_100.pdf#page=3) |
| Kodachrome 64 | 91% | 45% | 11% | [E-88 存档，第 4 页](https://125px.com/docs/film/kodak/e88-2009_06.pdf#page=4) |
| Fujifilm C200 | 100% | 69% | 33% | [C200，第 6 页](https://asset.fujifilm.com/master/emea/files/2020-10/98c3d5087c253f51c132a5d46059f131/films_c200_datasheet_01.pdf#page=6) |
| Fujifilm Pro 400H | 90% | 63% | 32% | [Pro 400H，第 8 页](https://asset.fujifilm.com/www/us/files/2025-06/c527de11d527fba4c71381a8f40d55ab/films_pro-400h_datasheet_01.pdf#page=8) |
| Fujifilm X-Tra 400 | 100% | 70% | 35% | [Superia X-Tra 400，第 6 页](https://asset.fujifilm.com/www/us/files/2025-06/8abba3dd9d004f44d1e9c7fdbdf5c520/films_superia-xtra400_datasheet_01.pdf#page=6) |
| Fujifilm Provia 100F | 95% | 51% | — | [Provia 100F，第 6 页](https://asset.fujifilm.com/www/za/files/2019-09/4ca5dfc19ecbea6b26c635b5079d6ff3/films_provia-100f_datasheet_01.pdf#page=6) |
| Fujifilm Velvia 100 | 86% | 55% | 32% | [Velvia 100，第 8 页](https://asset.fujifilm.com/www/us/files/2025-06/14e80ba87e379171ad7d2ac88321df48/films_velvia-100_datasheet_01.pdf#page=8) |

例如，VISION3 250D 的图表基于 5500 K 日光曝光、ECN-2 工艺、Status M 密度测量。Portra 400 基于日光曝光和 C-41 工艺。不同片种的曝光、冲洗和测量条件有差异。表格用于确定模拟参数。原厂没有对 FilmDragon 的实现做过标定。

### 五款借用曲线的模拟

- [Gold 200（E-7022），第 4 页](https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/E7022_Gold_200.pdf#page=4) 和 [UltraMax 400（E-7023），第 4 页](https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/E7023_max_400.pdf#page=4) 的曲线页没有列出 MTF。根据感光度和工艺，分别借用 Portra 160 和 Portra 400。感光度相近只能作为选择参考。
- Portra 800 Push 1、Push 2 沿用 Portra 800 的 MTF。E-4040 第 4 页的增感曲线描述曝光与密度的关系。两档增感仍使用各自的显影参数。
- Silver Push 为原创黑白模拟，借用 [TRI-X（F-4017），第 7 页](https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/f4017_TriX.pdf#page=7) 的 D-76 大罐、漫射视觉密度响应。黑白感光特性和银颗粒仍由 Silver Push 决定。

## 实现与限制

1. [Swift 采样与滤波系数](../Sources/FilmCore/FilmMTF.swift) 使用显影图的原始长边像素数 N 和所选画幅长边 L（mm）。每个像素对应 L/N mm，轴向奈奎斯特频率为 N/(2L) 周期/mm。例如 6000 px、35 mm 的轴向上限约为 85.7 周期/mm。减小画幅时，同一处细节对应更高的胶片空间频率。
2. 采样点之间按频率线性插值。超过末点时，以末点频率 F 和响应 M(F) 延伸为 `M(F) × exp(−2 × (f/F − 1))`。例如 Provia 图止于约 60 周期/mm，表中空缺处依此估计。零频率锚点和高频延伸由软件设定。
3. 采用零相位、近似旋转对称的响应。第一项为水平与垂直响应的乘积，第二项根据径向目标与乘积在对角线上的最大偏差估算。经逆余弦变换得到两组对称卷积系数，单侧最多 96 像素。斜向响应存在近似误差。
4. [Metal 内核](../Sources/FilmCore/TextureShaders.swift) 以中心像素为基准累加差值，镜像处理边界。超过 100% 的响应会产生负权重。用归一化的正中心瓣作为参考，在强反差边缘限制过冲，减少亮灯旁的黑边。实拍的强边缘与低反差测试条纹可能有不同响应。
5. [显影管线](../Sources/FilmCore/Renderer.swift) 在胶片扫描、负片输出变换及转入线性 P3 后，对含颗粒的 HDR 主图执行一次滤波，然后统一缩图、生成 SDR 底图和增益图。开启 MTF 时跳过旧乳剂散射，保留独立可控的片基反射。关闭胶片时整层旁路。

最终图像还受到原相机镜头、传感器、RAW 解码、光晕、缩图和编码的影响。这里没有反卷积相机系统。把 MTF 应用于含颗粒的最终图像也会改变颗粒频谱。成片的整体响应与单独测得的乳剂响应会有差异。
