# FilmDragon for iPhone

## 在自己的 iPhone 上安装

需要一台 Mac、支持手机系统版本的 Xcode 和一部运行 iOS 18 或更高版本的 iPhone。Duo 全屏布局需要 Xcode 27.1 或更高版本的 SDK。本版使用 Xcode 27.3 验证。

1. 从 [GitHub 最新发布页](https://github.com/MixroTao/FilmDragon/releases/latest) 下载 **Source code (zip)**，解压后打开 `FilmDragon.xcodeproj`。DMG 用于 Mac。
2. 在 **Xcode → Settings → Apple Accounts** 登录自己的 Apple 账户。连接并解锁 iPhone，按系统提示信任电脑并开启开发者模式。
3. 在 Xcode 左栏点最上方蓝色 **FilmDragon** 工程图标，在 **TARGETS** 下选择 **FilmDragon-iOS**，打开 **Signing & Capabilities**。
4. 勾选 **Automatically manage signing**，在 **Team** 选择自己的团队。个人测试可用 **Personal Team**。把 **Bundle Identifier** 改成自己的唯一标识，例如把 `com.yourname.filmdragon` 中的 `yourname` 换成独有的英文名称。后续更新保留相同的团队和标识。
5. 在顶部选择 **FilmDragon-iOS** 方案和自己的 iPhone，按 **⌘R** 编译安装。若首次启动提示开发者未受信任，在手机的「设置 → 通用 → VPN 与设备管理」核对自己的账户和应用后完成信任，再打开应用。

[Apple 免费个人团队](https://developer.apple.com/support/compare-memberships/)的描述文件从签发起有效 7 天，到期后用 Xcode 重新编译安装。只试用模拟器时可跳过签名配置，直接选择 iPhone 模拟器运行。

## 使用

- 编辑时隐藏状态栏。竖屏和 Duo 外屏把工具置于照片下方，直方图与缩略图并排。横屏展开后，直方图和工具位于照片右侧。半折叠时按系统报告的中缝分区。Duo 外屏仅支持竖屏和摄像头位于左上角的横屏。文件名与拍摄参数在照片顶部每 5 秒轮换，进入全屏后隐藏。
- 从相册、文件或系统「打开方式」导入 Apple ProRAW 和系统支持的相机 RAW。相册选择器优先读取 RAW 文件。若选中的照片只提供处理后副本，允许访问相应照片后可尝试找回原始资源。也可以从「文件」直接选择原始 DNG。
- 每张照片保留单独的调色参数，输出设置全局共享。轻点缩略图切换照片，点勾选按钮后可多选。更多菜单支持复制、粘贴、应用到全部、移出选片、查看导出记录和检查 HDR 文件。移出选片只清理临时副本。请在结束应用前导出，本版不保存跨次启动的项目。
- 点放大镜左侧的按钮切换全屏。双指捏合缩放照片，点放大镜切换适屏、100% 和 200%。在适屏时左右滑动切换照片。分屏时可拖动细线。点同心圆打开观片器，在照片任意位置单指滑动可相对移动镜片，抬指再落下时位置保持不变，双指上下滑动调整直径，捏合调整 100% 至 400% 的倍率。
- 外接键盘支持 ⌘C、⌘V、⌘A、⌘0、⌘[、⌘] 和 Z。轻点滑条右侧的数字可精确输入。
- 导出只处理选中项，多选时也可单独导出当前项。可存相册、选文件夹或调起分享菜单。文件夹内遇到重名时追加 `_V2`、`_V3`。相册中的重复显示名由系统管理。

## 渲染和内存

使用 Mac 版 FilmCore、色表和 Metal 内核。通过 CIRAWFilter 解码，关闭 RAW 的全局和局部曲线，保留机身基准曝光。存在可靠内嵌预览时才匹配曝光。高光恢复开关随系统和解码器的支持情况启用。默认 Apple HDR HEIC、长边 3072、质量 95，HDR 漫射白 203 nit、峰值 1000 nit，SDR 使用 RCM DRT、白点 120 nit。

为降低手机峰值内存，按输出尺寸请求带少量余量的缩小 RAW，胶片处理后在线性空间缩到目标尺寸。选择原图时保留原始解码分辨率。大图的胶片颗粒可能与 Mac 先全尺寸渲染再缩小略有差别。批量导出串行执行，内存不足时提示减小尺寸。拖动预览长边上限 1280，停止后上限 4096。更大尺寸的预览仅供构图和调色参考。

## 验证

1. `swift test` 检查共享代码、选片、调色、缩放和安全区布局。
2. 在一台专用 iPhone 模拟器上运行 Debug 版。将一张本地原片放入其应用沙盒的 Documents，用以下命令启动检查。选用带高光的 12 MP 或 48 MP ProRAW，避免使用已导出的 HEIC。
3. 看到 READY 后运行主机校验。部分模拟器把带 ISO 增益图的文件解码为 1×，因此在 macOS 上检查同一批文件的增益图、亮度余量和像素。实际屏幕表现和相册权限还需要真机验证。

```sh
app=studio.filmdragon.ios
docs="$(xcrun simctl get_app_container "$UDID" "$app" data)/Documents"
cp "$RAW" "$docs/"
xcrun simctl launch --terminate-running-process "$UDID" "$app" -MobileCheck
cat "$docs/Check.txt"
swift Tests/iOS/CheckProofs.swift "$docs"
```

在同一台模拟器上选中 `FilmDragon-iOS` 方案，按 ⌘U 测试胶片开关、观片器和自定义尺寸。使用 iPhone Duo 模拟器时，测试还会切换外屏、横竖内屏以及两个方向的半折叠状态，检查中缝、面板宽度、直方图和编辑状态。测试结果包含原片的预览截图，分享测试结果前请检查照片内容。

使用 `Packaging/build.sh ios` 创建本地未签名的 arm64 归档并写入 `dist/ios-builds.tsv`。该归档用于检查构建，不能直接安装。正式分发需要使用开发者团队签名，并按 [许可与署名](Licensing.md) 提供对应源码。
