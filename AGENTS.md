# FilmDragon 开发约定

- 后续更新使用原子提交。一个提交只处理一个目的，同时包含对应的测试和必要文档。无关的修改分开提交，逐次检查暂存区。
- 发布应用使用 `Packaging/build.sh`。核对 `dist/builds.tsv`、应用版本、DMG 校验值和源码提交。构建产物不提交到 Git。
- 用户说“同步到 GitHub”时，默认推送目标分支和对应版本标签，并发布该版本的 GitHub 正式 Release，设为 Latest。若用户另有明确范围，按当次要求执行。
- 同步前检查待推送的提交历史、标签、DMG 内容和内附源码，避免公开私人照片、测试样片、个人路径及无关的本地历史。
- Release 附上带版本号的 DMG、对应的 `.sha256` 文件和内容相同的 `FilmDragon.dmg`。通过首页按钮的 `releases/latest/download/FilmDragon.dmg` 实际下载，核对 SHA-256 与本地版本一致。
