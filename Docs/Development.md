# 开发与构建

用 Xcode 打开 `FilmDragon.xcodeproj`。Mac 选 **FilmDragon → My Mac**，iPhone 选 **FilmDragon-iOS → 设备名**。[iPhone 签名步骤](iPhone.md)

## 项目目录

- [FilmCore](../Sources/FilmCore) 是两端共用的显影引擎。Core Image 解码 RAW，Metal 处理胶片、色域和增益图，Image I/O 编解码 JPEG 和 HEIC。[色表和署名](../Sources/FilmCore/Tables/NOTICE.txt)
- [FilmDragon](../Sources/FilmDragon) 是 Mac 的 AppKit 界面。[界面文案](../Localizable.xcstrings)使用英文键，翻译时保留格式占位符。
- [FilmDragonMobile](../Sources/FilmDragonMobile) 是 iPhone 的 UIKit 界面，[LiteModel](../Sources/LiteModel) 管理选片、调色和布局。[手机文案](../Packaging/Mobile.xcstrings) · [应用图标](Icon.md)

## 在 Mac 上测试

在仓库根目录运行以下命令。把最后一行的路径换成自己的 RAW 文件。DragonCheck 使用 Metal，结果写入 `.build/Verification`。

```sh
swift test
swift run -c release DragonCheck
swift run -c release DragonCheck /path/to/camera.dng
```

## 打包

| 平台 | 命令 | 产物 | 构建记录 |
| --- | --- | --- | --- |
| Mac | `Packaging/build.sh` | 通用版应用、DMG 和 SHA-256 校验文件 | `dist/builds.tsv` |
| iPhone | `Packaging/build.sh ios` | 未签名的 arm64 归档 | `dist/ios-builds.tsv` |

Mac 版支持 Apple 芯片和 Intel。DMG 内含应用、许可和对应源码。脚本检查本地路径、签名、架构、语言文件和色表。发布前先用 `git fetch --tags` 取回已有版本。

Mac 版本号在 [Info.plist](../Packaging/Info.plist) 里，iPhone 版本号在 Xcode 的应用目标里。两端各自递增构建号，Debug 和 Release 共用计数，构建失败也会占号。[编号脚本](../Packaging/stamp-version.sh) 把记录写在 Git 公共目录下的 `FilmDragon` 或 `FilmDragon-iOS`，源码压缩包则用 `.build`。

工作区干净时，Mac 打包脚本创建本地标签 `v版本-build.构建号`。有未提交的改动时，版本记录带 `-dirty`，从源码压缩包构建时标记为 `source`。发布前按[分发检查](Licensing.md#分发检查)核对源码和许可。

## iPhone 渲染与测试

手机按导出尺寸预留少量余量解码 RAW，选择原图时按原始分辨率解码。胶片处理后在线性空间缩图。拖动滑条时预览长边上限为 1280 像素，松手后为 4096 像素。批量导出逐张处理，减少内存占用。

在专用模拟器上运行 Debug 版。把 `UDID` 设为模拟器标识，`RAW` 设为 ProRAW 原片路径，执行以下命令。看到 `READY` 后，在 Mac 上运行最后一行，检查增益图、亮度余量和像素。

```sh
app=studio.filmdragon.ios
docs="$(xcrun simctl get_app_container "$UDID" "$app" data)/Documents"
cp "$RAW" "$docs/"
xcrun simctl launch --terminate-running-process "$UDID" "$app" -MobileCheck
cat "$docs/Check.txt"  # 处理期间可重复查看
swift Tests/iOS/CheckProofs.swift "$docs"
```

在 Xcode 选中 `FilmDragon-iOS`，按 ⌘U 测试胶片开关、观片器和自定义尺寸。Duo 模拟器还会检查折叠和旋转时的布局。测试报告包含照片预览，公开报告请用可分享的样片。
