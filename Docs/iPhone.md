# FilmDragon for iPhone

在 Xcode 打开 `FilmDragon.xcodeproj`，选择 `FilmDragon-iOS` 和一台 iPhone。运行真机版前，在该目标的 Signing & Capabilities 选择自己的 Team。默认标识为 `studio.filmdragon.ios`。模拟器无需开发团队。最低系统为 iOS 18，Duo 全屏布局需 Xcode 27.1 或更高版本的 SDK。

## 使用

- 从相册、文件或系统「打开方式」导入 Apple ProRAW 和系统支持的相机 RAW。相册选择器优先读取 RAW 文件。若选中的照片只提供处理后副本，允许访问相应照片后可尝试找回原始资源。也可以从「文件」直接选择原始 DNG。
- 每张照片保留单独的调色参数，输出设置全局共享。轻点缩略图切换照片，点勾选按钮后可多选。更多菜单支持复制、粘贴、应用到全部、移出选片、查看导出记录和检查 HDR 文件。移出选片只清理临时副本。请在结束应用前导出，本版不保存跨次启动的项目。
- 轻点照片切换全屏，双击或点放大镜切换适屏、100% 和 200%。在适屏时左右滑动切换照片。对比模式可拖动分隔线。点同心圆打开观片器，单指移动，双指上下滑动调整直径，捏合调整 100% 至 400% 的倍率。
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

在同一台模拟器上选中 `FilmDragon-iOS` 方案，按 ⌘U 测试胶片开关、观片器和自定义尺寸。使用 iPhone Duo 模拟器时，测试还会从外屏展开到内屏再合起，检查面板位置以及胶片和观片器的状态。测试结果包含原片的预览截图，分享测试结果前请检查照片内容。

使用 `Packaging/build.sh ios` 创建本地未签名的 arm64 归档并写入 `dist/ios-builds.tsv`。该归档用于检查构建，不能直接安装。正式分发需要使用开发者团队签名，并按 [许可与署名](Licensing.md) 提供对应源码。
