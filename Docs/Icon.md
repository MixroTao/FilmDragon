# FilmDragon 的应用图标

[Mac 和 iPhone 共用的图标](../Packaging/FilmDragon.icon) 可以用 Icon Composer 打开。画布为 1024 × 1024，外部圆角和玻璃高光由系统绘制。

- **片基**　深棕色负片上均匀分布着细颗粒。背光来自右上方，穿过片孔，向左下方投出一道暖色光柱。
- **弥散光**　片孔周围的光晕较淡。沿左下方叠加三组径向渐变，让细长的白光向两侧和末端逐渐融入橙色光柱。
- **切边**　右上暗、左下亮。片孔轮廓参考 [Kodak 负片片孔示意](https://www.kodak.com/content/products-brochures/Film/How-to-read-a-Kodak-film-can-label.pdf#page=2)。
- **透光孔**　中央保留一块完整的暖白色，小尺寸下也能看清轮廓。

运行 `Packaging/preview-icon.sh`，在 `dist/Icons` 和 `dist/Icons/iOS` 查看两端的六种系统外观。首页使用 Mac 的 192 像素预览。

## 片基生成记录

[底图](../Packaging/FilmDragon.icon/Assets/01-Emulsion.png) 由内置 image_gen 生成。光晕、切边和透光孔用独立 SVG 绘制。

<details>
<summary>初版底图提示词</summary>

> Create an entirely new square 1:1 full bleed photographic texture layer for a premium photographic film app icon. Front-on macro of the deep amber cinnamon brown orange mask of real developed color negative film. The whole square including the corners is that film, richly varied dark translucent burnt sienna, umber, muted copper, russet and tobacco brown. Bold, tactile, conspicuously coarse clumpy analog color negative grain across the entire surface, high-speed pushed 16mm emulsion. Organic granular dye clouds visible at thumbnail size. One arresting graphic lighting effect: the intense light of a projector hidden BEHIND the film to the upper right pierces the film at EXACT CENTER and scatters in airborne haze. From a small blown-out warm white horizontal hot spot EXACTLY centered (only 22 percent of canvas width and 12 percent of canvas height, soon to be covered by a separate vector sprocket perforation), a SINGLE distinct luminous volumetric Tyndall shaft travels DIAGONALLY DOWN AND LEFT, aimed at the bottom left corner, 45 degrees, widening a little, gradually fading to warm golden apricot as it crosses out of the picture. Strong directional light, a coherent broad column with visible nearly parallel edges, a few delicate internal streaks of scattered light and fine illuminated particles that make it tangible. The brightest area is the center. Only faint reddish warm diffusion on the film above and to the right of center. Upper left and lower right are dark rich grainy reddish brown. A beautifully simple, dramatic, iconic high contrast composition. Strictly abstract photographic material and light, perfectly flat field, no perspective view, no light source at the corner, no objects, no film strip edges, no extra perforations, no lines or frames, no large bokeh, no sunburst, no stars, no flares, no text, no graphics, no border, no mask, no rounded corners or margins.

</details>

<details>
<summary>片基细化提示词</summary>

在初版底图上用内置 image_gen 分两次调整。先清除块状斑纹，再加均匀细颗粒。

> Retouch the supplied square film base texture. Preserve the exact composition and color palette, the warm white glow in the very center, the single broad Tyndall shaft of golden light from center to lower left, the muted rusty red light in the upper right and the deep reddish brown shadows. CHANGE ONLY THE TEXTURE. Rebuild all surfaces with exceptionally clean, silky continuous color gradients. Remove completely all low and medium frequency mottling, blotches, smudged patches and streaks, so the only changes in color are an elegant smooth falloff of light. Then apply a restrained layer of fine, crisp, evenly distributed photographic luminance grain, same density everywhere, microscopic random single-pixel grain, like a fine ISO 100 film scan. At thumbnail scale it must look immaculate and smooth. No clumps, no clouds of pigment, no stains, no dust, no sparkles, no bokeh, no paint, no canvas texture. Keep the dramatic direction and brightness of the light beam. Full bleed square without rounded corners, no text, no shapes or graphics.

> Preserve the supplied image exactly including its lighting, position, colors and its perfectly smooth gradients. Make one precise change: add a uniform overlay of clearly VISIBLE, fine, isotropic monochromatic random photographic grain over the whole image like a clean scan of a fresh ISO 400 35mm negative, similar to 6% monochromatic Gaussian noise with a 1 to 2 pixel grain size. Distinct fine sharp stippling visible at half resolution, on the shadow areas as well as lit areas. Very even grain, no spatial variation in its density or texture, no large dots. Preserve the beautiful pristine underlying gradients and clean amber shaft of light. No irregular smears, blotches, marbling, paint, dirty marks, stains, dust, scratches, glowing specks or big particle effects. Keep exactly the same flat square full bleed composition, no new objects or borders.

</details>

<details>
<summary>左上角和右下角的暗部调整</summary>

> Precise local shadow adjustment to the supplied film texture. Change ONLY the two darkest regions, in the upper LEFT and lower RIGHT. Lift their deep near-black shadows a little to a visibly richer, slightly lighter translucent chestnut brown film base (aim for a darkest value of #552213 in those regions). Blend with a very broad, silky, continuous falloff into the existing midtones; no visible patches or localized pools of light. Leave the upper right, the entire central area, the warm white central light and the golden beam to lower left exactly as they are. Keep the existing fine, even photographic grain at the same intensity. Preserve the full-bleed square crop and existing color palette. No more changes, no shapes, no dirty marks, no borders, no objects, no text.

</details>
