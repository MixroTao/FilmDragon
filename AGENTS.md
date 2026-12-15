# FilmDragon 开发约定

- 后续更新使用原子提交。一个提交只处理一个目的，同时包含对应的测试和必要文档。无关的修改分开提交，逐次检查暂存区。
- 发布应用使用 `Packaging/build.sh`。核对 `dist/builds.tsv`、应用版本、DMG 校验值和源码提交。构建产物留在本地。
- 在用户要求发布 GitHub 正式版时，为首页下载按钮提供名为 `FilmDragon.dmg` 的附件。核对 `releases/latest/download/FilmDragon.dmg` 下载结果与本地版本的 SHA-256 一致。
- 对外同步仅推送目标分支和对应版本标签，保留本地历史的私密性。
