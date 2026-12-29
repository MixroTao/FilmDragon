# FilmDragon 开发约定

- 后续更新使用原子提交。一个提交只处理一个目的，同时包含对应的测试和必要文档。无关的修改分开提交，逐次检查暂存区。
- 发布应用使用 `Packaging/build.sh`。核对 `dist/builds.tsv`、应用版本、DMG 校验值和源码提交。构建产物不提交到 Git。
- 日常修改只在本地提交、验证和打包。仅当用户明确要求同步 GitHub 时，才执行下面的同步和发布检查，推送目标分支和对应版本标签，并发布该版本的 GitHub 正式 Release，设为 Latest。一次同步完成后不自动延续到后续改动。若用户另有明确范围，按当次要求执行。
- 同步前检查待推送的提交历史、标签、DMG 内容和内附源码，避免公开私人照片、测试样片、个人路径及无关的本地历史。
- 所有 Mac 正式发布都要先通过 Apple 公证。按 Docs/Development.md 取得带公证凭据的应用，再用 `Packaging/release-assets.sh 版本号 构建号` 从公证版 DMG 验证并生成发布附件。只发布该命令成功生成的附件。公证仍在处理、失败或校验未通过时暂停发布，不回退到临时签名版。
- 每版 Release 只上传一份 `FilmDragon.dmg` 和对应的 `FilmDragon.dmg.sha256`。本地 `dist` 保留带版本号的文件，发布时在临时目录用固定文件名生成校验文件，确保其中的文件名为 `FilmDragon.dmg`。版本号写在标签和发布标题中。
- 发布后确认该版只有一份 DMG。通过首页按钮的 `releases/latest/download/FilmDragon.dmg` 实际下载，使用发布的校验文件执行 `shasum -a 256 -c FilmDragon.dmg.sha256`，核对 SHA-256 与本地构建记录一致。
