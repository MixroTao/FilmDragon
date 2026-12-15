# FilmDragon 的应用图标

[FilmDragon.icon](../Packaging/FilmDragon.icon) 可由 Icon Composer 直接打开。参考 [Apple 的分层指南](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer)，以 1024 × 1024 画布编排四层。底层使用满版橙色片基，向上依次为弥散光、切边和白光。中央轮廓取自 [Kodak 负片片孔示意](https://www.kodak.com/content/products-brochures/Film/How-to-read-a-Kodak-film-can-label.pdf#page=2) 的几何特征。外部圆角和玻璃高光交给系统渲染。

Xcode 的资源编译器会同时生成分层资源和兼容旧系统的 ICNS。运行 `Packaging/preview-icon.sh` 可把六种外观的预览导出到 `dist/Icons`。脚本调用 Xcode 26 自带的 Icon Composer。

## 底图生成记录

[01-Emulsion.png](../Packaging/FilmDragon.icon/Assets/01-Emulsion.png) 由内置 image_gen 生成。片孔轮廓、切边和弥散光分别使用独立 SVG。生成橙色背景的原始提示词如下。

> Create a square, full-bleed 1:1 BACKGROUND texture layer for an app icon about color negative film. The entire image, even the corners, is vivid, richly saturated warm burnt ORANGE tangible translucent photographic negative film base held against a lightbox, viewed perfectly straight on in extreme macro. A single concentrated soft diffused golden peach light glows through the film dead center. Compose a subtle, broadly feathered horizontal oblong glow about half the width and one third of the height, brightest right at center towards pale luminous warm yellow. Radiate into luminous tangerine and vermilion orange, fading towards richer burnt blood orange and slightly darker copper at the edges and corners. Almost gradient-smooth with extremely fine authentic silver-halide grain, the elegant warmth of a real analog negative. Clean iconic minimalism. No hard shape anywhere, just a continuous field of luminous glowing orange. No rays, no ring, no lens flare artifacts, no bokeh, no pattern, no dust or scratches. No holes or perforations yet, an exact geometric foreground will be layered separately. No illustration, no film strip, no objects. NO text, white margins, frame, borders, app icon template, mask or rounded corners. Just edge-to-edge square glowing emulsion.
