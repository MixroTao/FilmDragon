# 把 FilmDragon 装到 iPhone 上

准备一台装有 Xcode 的 Mac 和一部运行 iOS 18 或更高版本的 iPhone。Duo 全屏布局需要 Xcode 27.1 或更新版本。

1. 在 Mac 上打开[最新发布页](https://github.com/MixroTao/FilmDragon/releases/latest)，下载 **Source code (zip)**。解压，双击 `FilmDragon.xcodeproj`。
2. 在 **Xcode → Settings → Apple Accounts** 登录 Apple 账户。连上 iPhone，按提示信任电脑、开启开发者模式。
3. 点左栏最上方的蓝色 **FilmDragon** 图标，在 **TARGETS** 下选 **FilmDragon-iOS → Signing & Capabilities**。
4. 勾选 **Automatically manage signing**，在 **Team** 选自己的团队。免费账户选 **Personal Team**。把 **Bundle Identifier** 改成 `com.yourname.filmdragon`，将 `yourname` 换成自己独有的英文名。
5. 在顶部选 **FilmDragon-iOS** 和你的 iPhone，按 **⌘R** 安装。

首次打开若提示「未受信任的开发者」，到 iPhone 的「设置 → 通用 → VPN 与设备管理」里信任你自己的账户。

[免费签名](https://developer.apple.com/support/compare-memberships/)有效期为 7 天。到期后连上手机，在原工程里再按一次 **⌘R**。

## 拍完怎么调

点 **＋** 从相册或文件导入 RAW。富士相机拍的 RAF 可以直接从「文件」打开。调好一张，在 **···** 里复制调色，勾选其他照片再粘贴。点 **导出**，存到相册或文件夹，也可以直接分享。

- **看高光**　点「分屏」，左右拖动细线对比 HDR 和 SDR。
- **看颗粒**　点右上角的双圆环，在照片上单指滑动来移动观片器。双指上下滑动调镜框大小，捏合调倍率。

[返回首页](../README.md) · [开发与测试](Development.md)
