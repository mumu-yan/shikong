<p align="center">
  <img src="Docs/icon.png" alt="拾空应用图标" width="96" height="96">
</p>

<h1 align="center">拾空 · Shikong</h1>

<p align="center">
  <strong>按对话查看 Codex 在 Mac 上占了多少空间。</strong><br>
  A local storage inspector for Codex on macOS.
</p>

<p align="center">
  macOS 14+ · Apple Silicon · 简体中文 · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/mumu-yan/shikong/releases/download/v1.4.0/Shikong-1.4.0-macOS-arm64.dmg"><strong>下载拾空 v1.4.0 · DMG（Apple 芯片）</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/mumu-yan/shikong/releases/latest">最新版本与校验文件</a>
</p>

一次对话结束后，生成的图片、交互作品和记录可能还留在磁盘上。拾空把这些文件按对话归在一起，帮你找到占用最大的项目，查清素材被哪些对话引用，再决定要保留什么。

**扫描在本机完成。** 拾空不会自动清理文件。只有你勾选并确认后，它才会把通过复查的项目移到废纸篓。

![拾空空间概览，按类别显示磁盘占用，并列出占用最大的五个对话](Docs/overview.png)

*上图使用虚构的对话和容量数据。示例中的 5.60 GB 是 Codex 总占用，其中 856 MB 来自可清理的缓存与旧日志。*

## 下载安装

适用于搭载 **Apple 芯片（M 系列）** 且运行 **macOS 14 或更高版本** 的 Mac。Intel Mac 暂不支持。使用安装包无需安装开发工具。

1. [下载拾空 v1.4.0 安装包](https://github.com/mumu-yan/shikong/releases/download/v1.4.0/Shikong-1.4.0-macOS-arm64.dmg)，双击打开 DMG。
2. 将左侧的「拾空」拖到右侧的「应用程序」文件夹。如果已有旧版，请先按 ⌘Q 退出拾空。
3. 在访达中推出「拾空 1.4.0」磁盘映像，从「应用程序」打开拾空。

> **首次打开时请注意**
>
> 本版采用本地临时签名，未使用 Developer ID 签名，也未通过 Apple 公证。若 macOS 提示无法验证开发者，请先确认下载来源并核对下方的校验值。仅在信任该版本时，按 [Apple 官方说明](https://support.apple.com/zh-cn/102445) 前往「系统设置 → 隐私与安全性」，为拾空选择「仍要打开」。如提示文件损坏或存在恶意软件，请停止安装。

<details>
<summary>校验下载文件（SHA-256）</summary>

将 DMG 和同一版本的 [SHA256SUMS.txt](https://github.com/mumu-yan/shikong/releases/download/v1.4.0/SHA256SUMS.txt) 放在同一目录。在该目录打开终端，执行以下命令。

```sh
shasum -a 256 -c SHA256SUMS.txt
```

输出中应出现 `Shikong-1.4.0-macOS-arm64.dmg: OK`。如校验失败，请勿安装。

</details>

## 从源码运行

需要搭载 Apple 芯片的 Mac、macOS 14 或更高版本，以及带 Swift 编译器的 Xcode 命令行工具。若尚未安装，请先运行 `xcode-select --install`，等安装完成后再继续。

```sh
git clone https://github.com/mumu-yan/shikong.git
cd shikong
bash Scripts/build.sh
open "./拾空.app"
```

构建脚本在仓库根目录生成 `拾空.app`，并校验本机临时签名。你可以把它拖到「应用程序」文件夹。应用未经 Apple 公证，运行时无需 Python、Node.js 或后台服务。当前构建目标为 arm64，已在 macOS 14.8.5 和 Swift 6.0.3 下验证。

## 第一次打开

1. 在「空间概览」查看占用最大的对话。点开一项，对比对话记录、所属素材和其他关联文件的大小。
2. 在「全部对话」搜索标题、项目路径或对话 ID，也可以筛选已归档对话和子任务。在「素材库」打开文件详情，查看引用关系或在访达中定位。
3. 进入「清理建议」，先查看「缓存与旧日志」。要清理浏览缓存或插件目录缓存，请先保存工作，用 ⌘Q 退出 ChatGPT 和 Codex，并结束还在执行的 Codex 命令行会话。拾空会自动解锁对应项目。
4. 勾选目标，点击「移到废纸篓…」，核对完整路径和大小后确认。拾空会重新扫描，跳过已变化或受保护的项目。

## 哪些文件可以移走？

| 界面标记 | 范围 | 操作前须知 |
| --- | --- | --- |
| 可清理 | 已识别的网页缓存、代码缓存、插件目录缓存，以及超过 7 天的桌面诊断日志 | 缓存会按需重建，旧日志可能仍有排障价值 |
| 需确认 | 来源明确、未发现其他对话引用，且素材与所属对话均至少 24 小时未更新的生成图片或可视化作品 | 请先另存。可视化作品会整组移走，原对话的图片或预览可能失效 |
| 建议保留 | 上传附件、项目原件、置顶对话的素材，以及近期更新、共享、来源不明或扫描不完整的素材 | 仅供查看，无法勾选 |

对话记录、SQLite 数据库、账号配置、工作树和插件程序没有清理入口。**没有发现引用，也可能是唯一副本。** 其他应用中的引用、相对路径和部分编码路径无法可靠识别。

### 为什么移到废纸篓后空间没变？

同一磁盘卷内的文件移到废纸篓后仍占用空间。需要恢复时，请在访达的废纸篓中尝试「放回原处」。先确认重要文件仍可正常打开，再决定是否自行清空废纸篓。拾空不会代你清空。APFS 快照、克隆文件和缓存重建都会影响实际释放量。

## 隐私与后台运行

- 拾空只读打开本机对话索引，从记录中匹配文件路径。它不上传数据，也不把对话正文另存到磁盘。默认检查 `~/.codex` 及对应的 macOS 缓存、日志和应用支持目录，暂不支持自定义 `CODEX_HOME`。
- 项目原件仅按对话中提到的具体路径检查，不遍历整个项目。拒绝 macOS 的文件夹访问请求可能导致部分项目文件无法显示。
- 默认监听文件变化。对话和素材通常在数秒内更新，缓存与日志的变化每 5 分钟合并处理。按 ⌘R 可立即复扫。
- 关闭窗口后仍会监听。在「设置与说明」中可以暂停监测，按 ⌘Q 可彻底退出。卸载时退出拾空并移除 `拾空.app` 即可。

[阅读完整指南](Docs/guide.md) · 统计口径、引用识别、增量扫描和清理前复查

## 开发与测试

界面使用 SwiftUI 和 AppKit，记录解析使用 Swift 与 C。可从 [磁盘统计](Sources/Inventory.swift)、[引用匹配](Sources/References.swift)、[清理复查](Sources/Safety.swift) 和 [文件监听](Sources/LiveMonitor.swift) 阅读实现。

```sh
bash Scripts/test.sh
```

测试使用临时目录和模拟对话，覆盖压缩记录、增量读取、共享素材保护、文件变化与监听调度。废纸篓测试会将一份临时日志实际移到废纸篓，再取回。

另外两个脚本会访问本机数据。`bash Scripts/audit.sh` 只读扫描并打印统计，`bash Scripts/preview.sh` 生成界面截图。**分享之前请检查路径、缩略图和其他私人信息。**

欢迎提交 [Issue](https://github.com/mumu-yan/shikong/issues) 或 Pull Request。报告问题时请附上 macOS 版本、芯片型号和复现步骤，隐去对话内容、账号信息与真实文件路径。

## 许可证

拾空以 [MIT 许可证](LICENSE) 发布。仓库内附的 Zstandard 1.5.7 头文件与 arm64 静态库遵循其[原始 BSD 许可证](Vendor/zstd/LICENSE)，构建脚本会把该声明打包进应用。

拾空是独立开发的社区项目，与 OpenAI 无隶属关系。
