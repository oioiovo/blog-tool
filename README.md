# 博客桌面管理工具

应用管理 [oioiovo/blog](https://github.com/oioiovo/blog) 的文章、图片和站点配置。首次启动需要联网。应用会匿名克隆公开博客，从 `origin/main` 创建本地 `workspace` 分支。之后启动时会复用此仓库，自动拉取并合并更新。离线时可以继续编辑和保存，联网后点击同步重试。

## Windows 安装

在 [Releases](https://github.com/oioiovo/blog-tool/releases) 下载 Windows x64 的 `setup.exe`。默认安装在当前用户目录，支持覆盖安装、开始菜单快捷方式和卸载。覆盖升级保留数据。卸载会清理当前用户的本地仓库、未发布修改、草稿、回收站、设置、加密登录文件和 WebView2 缓存。安装版与便携版共用这些数据，卸载前请备份。静默卸载也执行清理，不会提示。卸载不会删除远端内容或撤销 GitHub 令牌。使用便携版时，请将 ZIP 完整解压到单独的目录，保留所有 DLL、`data` 和 `preview` 子目录。

- 安装包和 ZIP 均随附 Visual C++ 运行库。安装程序在缺少 [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/) 时会调用微软引导程序联网安装。使用 ZIP 时需自行确保系统有该运行时。
- 请安装 [Git for Windows](https://git-scm.com/downloads/win)。启动时依次检查 PATH、系统安装位置和当前用户安装位置，验证 Git 能运行且支持所需的 merge-tree 参数。安装后可点击「重试」。若变更了 PATH，请重新打开应用。
- 应用数据通常位于 `%APPDATA%\com.oioiovo\blog_admin\BlogAdmin`。首次运行会从 GitHub 克隆博客。图表预览本身无需联网。

## 数据存储

应用在系统应用支持目录下创建 `BlogAdmin`。其中 `repository/` 是独立的 Git 仓库，`drafts/` 保存未提交的自动草稿。最近的已保存版本由本地 Git 历史保留。卸载前请备份尚未上传的内容。

新建和导入文章会自动分配 12 位小写字母和数字组成的随机 ID。导入视为新文章，即使源文件已有 slug 也会分配新 ID。已有文章不迁移，重命名只修改标题。

文章树按 Markdown 中的 `dir` 分类，缺少该字段时沿用文件所在目录。新建和导入的文章保存在 `content/posts/` 根目录。移动文章或重命名分类会更新对应文章的 `dir`，保留文件位置。手动创建的空分类记录在本机的 `categories.json`，不会同步。删除分类会删除该分类和子分类中的文章文件。

macOS 保留 App Sandbox，默认数据路径为 `~/Library/Containers/com.oioiovo.blogAdmin/Data/Library/Application Support/com.oioiovo.blogAdmin/BlogAdmin/`。无需选择博客目录。旧版外部工作目录不会自动迁移或删除。升级前请先备份未同步的文章和图片。

需要支持 `git merge-tree --write-tree` 的 Git。macOS 会检测 Command Line Tools、Xcode 和 Homebrew 中的 Git。找不到时可在终端运行 `xcode-select --install`。Linux 需安装 libsecret 和系统密钥环服务。

## Markdown 预览

本地 SVG 通过 flutter_svg 直接绘制，文章、图片库和放大预览共用同一个图片组件。带有 HTML foreignObject 的复杂 SVG 可能缺少文字，建议使用 Mermaid 源码。

macOS 和 Windows 的分屏和预览模式支持 Mermaid 围栏代码块。点击图表可放大，滚轮或双指缩放，拖动查看局部，按 Esc 关闭。语法错误时保留源码并显示诊断。其他平台暂时仅显示图表源码。

内置 Mermaid 12.2.0 的浏览器发行文件和 MIT 许可证位于 `assets/mermaid/`。Mermaid 图表由 macOS WebKit 或 Windows WebView2 离线生成，不会上传到渲染服务。相同源码和主题的请求会合并，最多缓存 48 张 PNG（总计 24 MiB）。Windows 复用预览进程，空闲一分钟后释放，管道超时时自动切换到单次进程。运行 `dart tool/check_renderer.dart` 可检查连续渲染和超时恢复。升级时同步替换 npm 包中的 `dist/mermaid.min.js` 和 `LICENSE`。修改原生桥接代码或引擎后请重新构建应用。

## 窗口与主题

应用跟随系统切换明暗主题。拖动文章侧栏右侧的分隔线可调整宽度，双击恢复默认宽度。窄窗口会临时缩小侧栏或切换为抽屉，放大窗口后恢复之前的宽度。侧栏宽度、收起状态、目录折叠和图片库展开状态保存在本机应用数据目录的 `layout.json`，不随博客同步。

macOS 使用系统窗口自动保存机制，Windows 在当前用户注册表中记录窗口所在显示器、位置、常规尺寸和最大化状态。最小化退出后会恢复到最小化前的状态。显示器断开时回到主屏，并按当前缩放比例限制在可用区域内。Linux 保存到用户配置目录的 `window.ini`。

## 文章工作区

- 点击文章会在独立标签中打开，切换时保留未保存的内容。右上角可以查看所有标签或按大纲跳转到正文中的 Markdown 标题。大纲支持一至六级井号标题，跳过代码围栏。
- 目录和标签上的黄色圆点表示未保存或存在自动草稿，蓝色表示本地版本未发布，红色表示冲突待处理。悬停可查看状态。同步与发布前需保存所有标签中的修改。
- 删除文章或分类时，文章会逐篇放入应用数据目录的 `.post-trash/`。点击文章目录旁的回收站图标可恢复原文件或永久删除本机副本。恢复不会覆盖同名文件或相同文章 ID。回收站不上传，清理回收站不会清除 Git 历史。图片不进入文章回收站。
- 右键文章或打开编辑器的更多菜单，选择「文章历史」。可预览当前文件路径最近 50 个本地 Git 版本，只恢复这篇文章。恢复结果保留在本机，需要再次发布才会上线。
- 工具推送到 main 后，通过 GitHub Actions 接口按提交 ID 跟踪 deploy.yml。状态栏可跳转到对应任务、手动刷新或关闭。正常情况下每 15 秒查询一次，网络异常时 60 秒重试，限流时等待接口指定的时间，30 次后暂停。关闭状态栏或退出应用会停止查询。建议为令牌添加 Actions 只读权限，权限不足时应用会尝试匿名读取公开的部署状态。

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

Windows x64 构建需要 Visual Studio C++ 桌面工具和 .NET Framework 4.8。CMake 下载并校验 WebView2 SDK，编译独立的预览程序。CI 使用 Inno Setup 6 制作安装包。原生验收脚本仅在全新的 GitHub 托管运行器执行，检查安装、中文路径、实际 WebView2 渲染、非法输入恢复、覆盖安装、匿名克隆、重启同步和覆盖升级保留数据及卸载清理范围。验收文章仅写入运行器的本地副本。

## 自动构建与发布

[下载最新版本](https://github.com/oioiovo/blog-tool/releases/latest) · [查看构建记录](https://github.com/oioiovo/blog-tool/actions/workflows/build-desktop.yml)

推送到 main、向 main 提交 PR 或手动运行 Build Desktop App，都会在 Windows 和 macOS 上执行检查、测试并打包。临时产物保留 14 天。Windows x64 请完整解压后运行 `blog_admin.exe`。macOS 通用包内含 `Blog Admin.app`，支持 Apple 芯片和 Intel。当前未配置 Windows 发行商签名和 Apple Developer ID 签名、公证。

发布正式版时，先更新 `pubspec.yaml` 中的版本号及构建号，提交并推送。确认 CI 通过后，给对应提交推送匹配的版本标签。例如版本 `1.0.1+2` 对应 `v1.0.1`。

```sh
git tag -a v1.0.1 -m 'Blog Tool v1.0.1'
git push origin v1.0.1
```

标签触发的双平台构建都成功后，工作流校验两个 ZIP 和安装包并创建 GitHub Release，附带 SHA256SUMS.txt。发布使用仓库内置 GITHUB_TOKEN，无需配置个人令牌。博客网站仍由博客仓库单独部署。


### 跨平台文件名

导入图片时自动处理 Windows 设备名和同名文件，文件主名最多保留 60 个字符。上传草稿及发布前检查 Git 目录树，包括文件及目录大小写冲突、Windows 非法字符、设备名、尾部空格或句点、超过 255 字节的路径分段及长度达到 260 的仓库相对路径。实际可用路径长度也取决于设备的应用目录和系统设置。检查失败时保留本地文件，不更新远端。

### 内置字体

界面和预览正文使用 Geist，Markdown 编辑区与代码使用 JetBrains Mono，中文均回退到 Noto Sans SC。Mermaid 离线加载同一份 Geist 和 Noto Sans SC。字体来自 Google Fonts 的 [Geist](https://github.com/google/fonts/tree/main/ofl/geist)、[JetBrains Mono](https://github.com/google/fonts/tree/main/ofl/jetbrainsmono) 和 [Noto Sans SC](https://github.com/google/fonts/tree/main/ofl/notosanssc)，对应的 SIL OFL 1.1 许可证随字体一同打包在 `assets/fonts/`。
