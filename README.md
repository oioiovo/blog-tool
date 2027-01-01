# 博客桌面管理工具

应用管理 [oioiovo/blog](https://github.com/oioiovo/blog) 的文章、图片和站点配置。首次启动需要联网。应用会匿名克隆公开博客，从 `origin/main` 创建本地 `workspace` 分支。之后启动时会复用此仓库，自动拉取并合并更新。离线时可以继续编辑和保存，联网后点击同步重试。

## 数据存储

应用在系统应用支持目录下创建 `BlogAdmin`。其中 `repository/` 是独立的 Git 仓库，`drafts/` 保存未提交的自动草稿。最近的已保存版本由本地 Git 历史保留。卸载前请备份尚未上传的内容。

新建和导入文章会自动分配 12 位小写字母和数字组成的随机 ID。导入视为新文章，即使源文件已有 slug 也会分配新 ID。已有文章不迁移，重命名只修改标题。

文章树按 Markdown 中的 `dir` 分类，缺少该字段时沿用文件所在目录。新建和导入的文章保存在 `content/posts/` 根目录。移动文章或重命名分类会更新对应文章的 `dir`，保留文件位置。手动创建的空分类记录在本机的 `categories.json`，不会同步。删除分类会删除该分类和子分类中的文章文件。

macOS 保留 App Sandbox，默认数据路径为 `~/Library/Containers/com.oioiovo.blogAdmin/Data/Library/Application Support/com.oioiovo.blogAdmin/BlogAdmin/`。无需选择博客目录。旧版外部工作目录不会自动迁移或删除。升级前请先备份未同步的文章和图片。

需要支持 `git merge-tree --write-tree` 的 Git。macOS 会检测 Command Line Tools、Xcode 和 Homebrew 中的 Git。找不到时可在终端运行 `xcode-select --install`。Linux 需安装 libsecret 和系统密钥环服务。

## GitHub 授权

浏览、同步公开内容和本地保存无需授权。上传草稿或发布之前，请在顶部点击「连接 GitHub」。

1. 选择「在 GitHub 创建令牌」，打开 [GitHub 细粒度个人访问令牌页面](https://github.com/settings/personal-access-tokens/new)。
2. 设置合适的有效期，资源所有者选择 `oioiovo`，仅选择 `blog` 仓库。将 Contents 设为 Read and write。
3. 将令牌直接粘贴到应用内的隐藏输入框，点击「验证并保存」。应用检查 GitHub 身份和账号的仓库推送权限，实际写入还取决于令牌权限与分支规则。

凭据保存在系统安全存储中。推送时通过子进程环境传入限定仓库的 HTTPS 请求头，不写入 Git 地址、命令参数或仓库配置。点击「GitHub 已连接」可以替换令牌或断开本机连接。若要撤销令牌，请在 GitHub 中删除它。详见 [GitHub 令牌管理文档](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens)。

## 本地写作


- 输入暂停约 450 毫秒后，文章和 README 的编辑内容会写入 应用数据目录中的 `drafts/`。再次打开同一路径时可恢复。自动草稿仅在这台设备上保存。
- 使用 ⌘S / Ctrl+S 或保存按钮将当前文章写入仓库并创建本地版本。站点配置使用「保存全部」。新增、删除、移动和上传图片也会记录版本。
- 「草稿与版本 → 本地版本与恢复」列出近期内容版本。恢复会为全部受管理内容创建一次新提交，保留恢复前的历史。
- 远端不可用时仍可编辑并保存。重连后点击顶部同步按钮。请勿手动清理应用仓库或在其中切换分支。

## 跨设备草稿

**公开仓库的草稿分支和提交历史也会公开。** 不要上传需要保密的文章、图片或配置。删除文件或正式发布都不会抹去已有的远端历史。

1. 在第一台设备保存文章，选择「草稿与版本 → 上传并同步草稿」。确认后应用合并远端更新，将全部已保存的博客内容快照推送到 `origin/drafts`。
2. 在另一台设备打开已有的同一仓库，选择「拉取远端草稿」。首次使用任一草稿同步操作后，该设备启动和手动同步时也会拉取草稿。
3. 编辑完成后再次选择「上传并同步草稿」，让其他设备取得新的版本。普通保存和启动同步都不会自动推送。

## 合并和发布

同步先保存本地仓库的内容变化，再获取远端分支。可以快进时直接快进，否则使用 Git 三方合并。遇到冲突时尝试按 Markdown 属性、JSON 字段及具备稳定标识的列表项合并。其余冲突可查看共同版本，选择本地、远端或编辑最终文本。保留两张同名图片时，远端副本使用新名称，完全来自远端的文章会更新标准 Markdown 图片路径。请手动核对双方都修改过的文章引用。

暂缓处理会取消当次冲突合并，下次同步重新计算，未完成的选择需要重做。同步成功前不能发布。涉及源码的冲突请在外部 Git 工具中检查。

发布前会检查最终版本中的文章 ID 冲突、元数据、冲突标记、Markdown 站内文章链接和本地图片引用。站内链接检查覆盖 /posts/ 和 /blog/posts/，不请求外部网址。

发布前先保存当前编辑和站点配置。点击「发布」同步远端并选择文件，检查关联图片、重命名和删除清单，再确认推送。应用使用临时索引，以远端正式版本为父提交生成一次发布提交。发布范围为 `content/posts`、`content/README.md`、`public/images` 和站点的三个 JSON 配置文件。未发布内容继续保留。遇到远端抢先更新时重新同步和确认，应用不会强推。

只有推送到 `main` 会触发本项目的网站部署。应用显示推送结果，部署进度请查看 GitHub Actions。开发目录的本地 `main` 不会被自动切换或更新。

## 开发与检查

在 `blog-tool` 仓库根目录执行以下命令。

```sh
flutter pub get
flutter run -d macos
flutter analyze
flutter test
```

同步测试使用临时本地裸仓库和两个客户端，不向真实的 GitHub 仓库推送。

在本仓库推送 `v*` 标签或手动运行 Build Desktop App 工作流，可生成 Windows 和 macOS 安装包。博客网站的部署仍由博客仓库管理。
