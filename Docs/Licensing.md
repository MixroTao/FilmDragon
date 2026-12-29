# FilmDragon 许可与署名

FilmDragon 的程序和构建脚本采用 [GNU GPL 第 3 版](../LICENSE)，标识为 `GPL-3.0-only`。本项目选择这一版本以覆盖基于 spektrafilm 进行的胶片模拟开发。上游的授权、独立数据文件和其他材料分别列在下表。

| 材料 | 许可与来源 | 分发处理 |
| --- | --- | --- |
| [压缩 RAF 解包](../Sources/FilmCore/RAFCompression.swift) | 预测和残差解码参考 [LibRaw 的富士解码器](https://github.com/LibRaw/LibRaw/blob/master/src/decoders/fuji_compressed.cpp) | 依 [LGPL 2.1 第 3 条](https://spdx.org/licenses/LGPL-2.1-only.html) 选择 GPL 第 3 版分发 Swift 改写部分。[NOTICE](../Sources/FilmCore/Tables/NOTICE.txt) 保留作者、来源和修改记录。 |
| 胶片模拟程序 | Andrea Volpato 的 [spektrafilm 参考版本](https://github.com/andreavolpato/spektrafilm/tree/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc) 使用 [GPLv3](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/LICENSE) | FilmDragon 以 Swift 和 Metal 实现显影、光晕和颗粒。保留来源、修改说明和 GPL 全文。 |
| `Stocks.json`、`Emulsions.json`、`Spectral.rgb16f` | 基于 Andrea Volpato 的胶片配置和光谱数据，沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) | 保留[上游声明](../Sources/FilmCore/Tables/SPEKTRAFILM_LICENSE.txt)、作者、来源和[改动记录](../Sources/FilmCore/Tables/CHANGELOG.txt)。再分发改编数据时维持相同许可或适用的兼容许可。普通照片无需套用此数据许可。 |
| `CanonLenses.json` | [Lensfun 镜头数据库](https://github.com/lensfun/lensfun/tree/87f8212fb2378b23f40b02cb9c826894970ebb3a/data/db) 的佳能参数，沿用 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) | 仅提取数据，保留 [NOTICE](../Sources/FilmCore/Tables/NOTICE.txt) 中的来源、修改记录和许可。 |
| 颜色转换参考与 ACES 表 | [OpenColorIO](../Sources/FilmCore/Tables/OCIO_LICENSE.txt) 和 [Colour](../Sources/FilmCore/Tables/COLOUR_LICENSE.txt) 的 BSD 三条款声明 | 在源码及应用资源中保留各自版权、条件和免责声明。 |
| Ultra HDR 输出 | OwenYou 的 [hdr-tiff-to-uhdr-jpg](https://github.com/OwenYou/hdr-tiff-to-uhdr-jpg/tree/ae064afa11e4f764158f374187c49c9680633f7b) | 仅参考流程、参数和数学关系。项目的 [NOTICE](https://github.com/OwenYou/hdr-tiff-to-uhdr-jpg/blob/ae064afa11e4f764158f374187c49c9680633f7b/NOTICE.md) 将 Apache-2.0 标给 libultrahdr，[README](https://github.com/OwenYou/hdr-tiff-to-uhdr-jpg/blob/ae064afa11e4f764158f374187c49c9680633f7b/README.md#license) 另列 libjpeg-turbo。未找到对 Python 包装代码的通用授权。 |

FilmDragon 使用自己的 Swift 封装和系统编码器。当前版本没有随附 OwenYou 的 Python 源码、libultrahdr 或 libjpeg-turbo。不能将第三方库的许可扩大到整个参考仓库。若以后需要直接移植其源代码，请先核实该部分授权。可参考 [GitHub 对无许可证仓库的说明](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository)。

## 分发检查

1. 源码保留 [LICENSE](../LICENSE) 和 [Tables](../Sources/FilmCore/Tables/) 中的声明。修改程序或数据时注明修改内容和日期。
2. 分发应用时同时向接收者提供该版本的完整对应源码和构建脚本。发布下载时可直接提供包含源码包的 DMG。若单独分发应用，在同一下载位置提供对应源码，无需另外付费。详见 [GPLv3 第 5 和第 6 条](https://spdx.org/licenses/GPL-3.0-only.html)。
3. 应用的“帮助”菜单可以打开包含[署名与许可](../Sources/FilmCore/Tables/NOTICE.txt)的资源目录。
