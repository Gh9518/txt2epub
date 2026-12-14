# txt2epub

KOReader 插件：一键把 TXT / Word / Markdown / HTML / RTF 转成带多级目录和排版精修的 EPUB，并可把 EPUB 转成 Kindle 原生 AZW3。输出保存在原文件同目录。

菜单入口：**工具 › TXT2EPUB**，共三项：**转换EPUB / 排版设置 / 转换AZW3**。

## 一、安装

1. 解压发布包，得到 `txt2epub.koplugin/` 目录。
2. 整个复制到 KOReader 的 `plugins/` 目录：
   - Kindle / Kobo：`koreader/plugins/`
   - Android：`Android/data/org.koreader.ko_reader/files/plugins/`
   - 桌面版：KOReader 安装目录下的 `plugins/`
3. **完全退出并重启** KOReader，打开任意文档，「工具」菜单下出现「TXT2EPUB」即安装成功。

## 二、使用

1. 在 KOReader 打开文档，或从菜单的文件选择器中选文件。
2. 点「转换EPUB」，完成后弹框问是否立即阅读：点「立即阅读」直接打开，点「稍后再说」留在原书。输出已存在会自动覆盖旧输出，不覆盖源文件。
3. 想调整排版：点「排版设置」→「样式设置」/「字体设置」，改完重新转换即生效。可用「排版预览」先生成迷你 EPUB 看实际效果。
4. 想转 Kindle 格式：把生成的 EPUB 用「转换AZW3」转成 `.azw3`（只接受 `.epub` 输入）。

| 扩展名 | 转换方式 | 目录来源 |
| --- | --- | --- |
| `.txt` | 插件自解析 | 章节标题 / 空格缩进 |
| `.docx` | 自解析 OOXML | Word 标题样式，缺失时从正文恢复 |
| `.md` / `.html` / `.htm` | 插件自解析 | `#`~`######` / `<h1>`~`<h6>` |
| `.rtf` | 插件自解析 | 粗体段 + 章节规则，正确解码 Unicode |
| `.doc` / FB2 / EPUB | 已打开文档的 DOM 兜底 | `getToc()`，缺失时从正文重建 |

**排版设置**：样式设置在「预设…」（标准/紧凑/宽松）基础上做微调（行高/段距/首行缩进/字号/字距/对齐）；字体设置分标题/目录/正文三类角色，另有英文/数字个性字体，均以该字体自身渲染名字显示。

**日志**：源文件同目录的隐藏文件 `.txt2epub.log`（需在文件管理器开启「显示隐藏文件」），记录章节识别、逐章进度与错误栈，排查问题时提供它。

## 三、转换 AZW3

- **引擎**：内置 ARM 静态转换器 boko 0.6.0（GPL-3.0-or-later），完整转换，支持上千章节、长文本、中文，不截断。boko 不可用时明确报错。
- **样式与字体**：一律沿用源 EPUB 自带，无单独覆盖选项。要换样式请先用「排版设置」重生成 EPUB。字体写成多个候选名以便 Kindle 匹配；书内字体若被阅读器全局设置覆盖，请在 KOReader 关闭「覆盖出版商字体」，或在 Kindle 原生 `Aa → Font` 选 **Publisher Font** 并把字体文件放进 `fonts/` 目录。
- **封面**：沿用源 EPUB 的整页 CSS 封面，固定大小、不随正文字号缩放、不分页；作者有则保留，无则写 `txt2epub`。
- **许可与前提**：boko 为 GPL-3.0，非商用开源社区分享合规，商用需另行评估；设备需允许 KOReader 执行外部二进制。

## 四、主要特性

- **多级目录**：卷 → 章 → 节三级嵌套，生成真正的 EPUB3 `nav.xhtml` + EPUB2 `toc.ncx`。
- **稳健识别**：中文数字/特例标题校验、误判过滤、段落回流；无标题时按空格缩进切分。
- **排版预设**：紧凑 / 标准 / 宽松，烘焙进 `style.css`，墨水屏友好。
- **本地字体**：标题/目录/正文角色字体 + 英文/数字个性字体，所见即所得。
- **前置信息剥离**：书首「书名/作者/简介」自动识别，简介独立成页，不污染第一章。
- **低内存 / 纯 Lua**：DOCX 流式「解压即解析」、逐章惰性转换、超大章 256 KB 分片、内置 ZIP 写入器，大部头不崩。

## 五、常见问题

| 现象 | 处理 |
| --- | --- |
| 菜单不显示 / 其它插件也消失 | 确认目录名为 `txt2epub.koplugin` 且在 `plugins/`，并已完全重启 KOReader。 |
| 空书 / 只有标题没正文 | 提供 `.txt2epub.log` 与源文件结构。 |
| 转 docx 被 Killed | 重启 KOReader 后用菜单「选择文件」直接选 docx，避开原生 DOM 渲染。 |
| EPUB 重复转换出现两个目录 | 自动剔除源书名页，只留新生成的一张；输出另存 `xxx_epub.epub`。 |
| 大书转换卡死 / 重启 | 已改为逐章「取正文→写盘→释放」，重新转换即可。 |
| 字体和排版不对 | 见上文「转换 AZW3」的字体说明；或在 KOReader 关闭全局字体覆盖。 |

更多排错见 `.txt2epub.log`；详细的版本变更见 [CHANGELOG.md](CHANGELOG.md)。

## 六、致谢与开源借鉴

- [AnkioTomas/moon](https://github.com/AnkioTomas/moon)：稳健章节识别与段落回流合并。
- [doudou-xsz/txtstyle.koplugin](https://github.com/doudou-xsz/txtstyle.koplugin)：排版预设参数模型与字体枚举。
- [michael-galaxy/toc_extractor.koplugin](https://github.com/michael-galaxy/toc_extractor.koplugin)：多级目录识别思路。
- [zacharydenton/boko](https://github.com/zacharydenton/boko)：AZW3 转换引擎，随包附带其 ARMv7 静态二进制 `bin/boko`（v0.6.0，GPL-3.0-or-later），许可证文本见 `bin/LICENSE.boko`。

本插件运行于 [KOReader](https://github.com/koreader/koreader) 之上。
