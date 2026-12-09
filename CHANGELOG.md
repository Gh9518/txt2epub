# Changelog

各版本功能与修复的精简记录（保留关键技术结论）。日常使用请看 [README.md](README.md)。

## v3.1.0（2026-12-09）
- **转换完成后询问是否立即打开书籍**：此前转换成功只弹「✓ 转换完成：共 N 章」InfoMessage，需用户自己去文件管理器找输出文件。本版把成功提示升级为 ConfirmBox——文案保留章节数与保存路径，末尾加「是否立即打开阅读？」；点「**立即阅读**」直接用 `self.ui:switchDocument(out_path)` 打开刚生成的 EPUB（与排版预览同一条安全路径，打开前先 `onSetupShowReader`），点「**稍后再说**」留在原文档。所有转换入口（TXT 标题/单章/缩进、DOCX、RTF、Markdown/HTML、DOM 兜底）统一走新增的 `_notify_converted()` / `_open_converted()`。
- **稳健性**：打开前先清除预览会话标记，避免 `switchDocument` 触发的 `onCloseDocument` 被误判为「退出预览」而弹「转换原书」询问；无阅读器实例 / 输出文件不存在 / `switchDocument` 抛错均 `pcall` 保护并降级为 InfoMessage 路径提示，绝不拖崩 KOReader。
- `test/test_open_after_convert.lua` 新增 47 项断言（弹框文案/按钮、立即阅读调用 switchDocument、稍后再说不切换、无 ui/文件不存在/切换异常三种降级、清除预览会话、6 个转换入口统一走新提示），Lua 5.3 与 LuaJIT 双解释器全通过；`test_runtime.lua` 完成提示断言同步适配 ConfirmBox（该套件既有 mock 时序基线例外不变）；全套 30 套件各 29 通过 / 1 既有基线例外，Lua 语法全过。

## v3.0.0（2026-12-09）
- **退出预览后可直接转换原书**：`switchDocument` 打开预览会关闭原书，此前看完预览需手动重开原书才能转换。本版通过监听文档关闭事件 `onCloseDocument` 解决——点预览时把"预览前的原书路径 + 会话标记"存入全局设置（跨插件实例重建保持）；当用户退出的是**预览文件**时（靠 `self.ui.document.file == 预览路径` 精确区分于"切换预览时关闭原书"那次），延迟弹框「是否立即转换之前的书？」——点「立即转换」直接对原书路径启动转换，点「暂不转换」退出。
- **稳健性**：`CloseDocument` 在 `closeDocument()` 之前派发、此时文档路径仍可读；弹框用 `UIManager:nextTick` 延迟到 ReaderUI 销毁流程之后；全程 `pcall` 保护；会话在任何时刻只有一份、退出即清除；无会话时 `onCloseDocument` 安全返回（KOReader 每次关书都会触发该事件，不影响正常阅读）。
- `test_preview.lua` 增补 14 项会话/事件断言（记录原书、关闭原书不误触发、退出预览弹框、立即转换回调、无会话安全返回），双解释器 49 项全通过；全套 28 套件各 28 通过 / 1 既有基线例外（`test_runtime` mock 时序）；Lua 语法全过。

## v2.9.0（2026-12-09）
- **排版预览输出位置改进**：预览 EPUB 不再写到源文件同目录，改为固定临时路径——优先 `TMPDIR`、其次 `TEMP`、缺省 `/tmp`，文件名固定 `txt2epub_排版预览.epub`。这样**不在书籍目录显示**、**每次预览覆盖同一份**、**始终只占一个文件**（实测覆盖前后 inode 不变），既不污染源目录/正式输出，也不会在书籍列表里积累预览文件。新增 `preview_output_path()` 纯函数统一路径来源；降级提示同步标注「临时文件，每次预览覆盖」。
- `test_preview.lua` 增补 6 项路径断言（固定文件名、复用同一路径、位于临时目录、与当前书籍无关、打开路径一致），双解释器 35 项全通过；全套 28 套件各 28 通过 / 1 既有基线例外（`test_runtime` mock 时序）；Lua 语法全过。

## v2.8.0（2026-12-09）
- **修复字体预览残留 bug**：`preview_font()` 里还有一处 `pcall(Font.getFace, path, 24)` 点号调用（v2.7.0 只修了 font_func），改为冒号调用，同源问题一次清干净。
- **新增「排版预览…」**（排版设置下第三项）：用**当前转换设置**（预设 + 三类角色字体 + 个性字体 + 首行缩进 + 字距/对齐等）生成一份迷你 EPUB（约 8KB）并用 KOReader 打开，内容为多级标题（卷/章/节）+ 中文/英文/数字混排示例，真机直观确认字体/行距/段距/缩进/对齐效果。复用正式转换同一套 CSS/章节构建块，所见即所得；写到源文件同目录 `txt2epub_排版预览.epub`，不动源文件与正式输出；全程 pcall 保护，无阅读器实例时降级为路径提示，绝不拖崩 KOReader。
- **关机原因诊断**（附 `Kindle关机原因诊断报告.md`）：分析 Kindle 系统崩溃日志 + KOReader crash.log + 插件日志，结论——**非电量耗尽（崩溃时电量 40%）、非 txt2epub bug（转换 22:32:43 成功、crash.log 无其报错）**，真因是 KOReader 环境内存耗尽（`systemMemoryCritical` ×18）触发系统主动 shutdown + SIGKILL 强杀重启。给出精简插件/删无效字体/关后台任务等建议。
- 新增 `test_preview.lua`（29 项双解释器通过）；更新 `test_font_settings.lua` / `test_menu_v240.lua` 排版设置项数断言（2→3）；全套 28 测试套件在 Lua 5.3 与 LuaJIT 下各 27 通过 / 1 既有基线例外（`test_runtime` mock 时序）；9 个 Lua 文件语法检查全通过。

## v2.7.0（2026-12-08）
- **修复「字体设置不能根据字体预览样式」**：`gen_font_picker` 的 `font_func` 原用点号调用 `pcall(Font.getFace, font.path, size)`——KOReader 真实签名是冒号方法 `function Font:getFace(font, size, faceindex)`，内部依赖 `self.fontmap`/`self.faces`/`self:isRealBoldFont()`，点号调用使 `self` 错位成字体路径字符串，内部报错被 pcall 吞掉而恒返回 nil，字体名回退默认 face。改为冒号调用 `Font:getFace(font.path, size)`，`self` 正确传入，字体名按其自身字体渲染（所见即所得）。测试桩同步改为冒号方法并在内部断言 `self == FontMock`，防止点号调用回归。
- **删除「目录正则…」一级入口**：确认该设置是「识别章节标题（生成目录）的规则」而非目录视觉样式，按用户选择删除一级入口、章节识别用内置规则。一级菜单由三项精简为两项：**开始转换 / 排版设置**。`get_pattern()` 仍读取历史保存的自定义正则以兼容旧转换结果，`edit_pattern`/`gen_regex_menu`/`gen_pattern_menu` 保留供旧调用方兼容，但不再挂到菜单。
- **样式设置默认「标准」并调序**：预设顺序由「紧凑/标准/宽松/自定义」改为「**标准/紧凑/宽松/自定义**」；`get_style_name()` 无设置时默认返回 `standard`，首项「标准」默认被选中。
- **字体设置改名与调序**：「个性字体…」子目录改名「**个性设置…**」；角色字体顺序由「标题/正文/目录」改为「**标题/目录/正文**」。字体设置最终为：标题 / 目录 / 正文 + 个性设置（英文/数字）。
- 更新 `test_font_settings.lua`（58 项）、`test_script_fonts.lua`（41 项）、`test_menu.lua`、`test_menu_v240.lua` 断言；全套 28 测试套件在 Lua 5.3 与 LuaJIT 下各 27 通过 / 1 既有基线例外（`test_runtime` mock 时序，与本轮无关）；8 个 Lua 文件语法检查全通过。

## v2.6.0（2026-12-08）
- **样式设置合并「自定义参数」到「自定义」**：预设由「紧凑/标准/宽松/自定义/自定义参数」5 项精简为「紧凑/标准/宽松/自定义」4 项；点「自定义」即切换到 custom 预设并直接展开自定义参数子菜单（callback + `sub_item_table_func` 双写入，兼容两种点击路径）。
- **字体设置重构**：① 移除「中文字体」——中文跟随所在角色字体（标题用标题字体、正文用正文字体），与正文字体重复；② 英文/数字两类字体归入「个性字体…」子目录（字体设置由 6 项变 4 项：标题/正文/目录/个性字体…）；③ 个性字体首选「默认（跟随角色字体，推荐）」：标题里的数字字母用标题字体、目录用目录字体、正文用正文字体，只有个性设置才覆盖。converter 同步移除 `font_cjk`/`.t2e-cjk`，`markup_script_html()` 只拆英文/数字、中文不再拆字。
- **「文本规则」改名「目录正则…」并简化**：一级第三项点击直接打开正则输入框——输入框**预填当前正则文本**（自定义值或内置主规则），下方「恢复默认 / 取消 / 应用修改」；移除 v2.4/2.5 的模板预选下拉。保持内置主规则原样或留空并「应用修改」＝用内置多条稳健识别，不会误存单条规则。`gen_pattern_menu()` 作为兼容入口保留，一级不再使用。
- **首行缩进 / 缩进步长移入自定义样式**：从「文本规则」移到「排版设置 › 样式设置 › 自定义」参数菜单；二者仍为全局设置（作用于所有预设 / TXT 层级识别），非 custom 私有字段。缩进步长改为引导式数值下拉（2/3/4/5/6/8 空格 + 手动输入），首行缩进下拉「跟随预设」项补上预设说明；两处在自定义菜单里用 `text_func` 实时显示当前值。
- 更新 `test_script_fonts.lua`（40 项）、`test_menu.lua`、`test_menu_v240.lua`、`test_font_settings.lua` 断言以匹配新结构；全套 28 测试套件在 Lua 5.3 与 LuaJIT 下各 27 通过 / 1 既有基线例外（`test_runtime` mock 时序）。

## v2.5.0（2026-12-08）
- **字体选择器精简**：移除「预览当前字体…」「手动输入字体名…」两项——字体列表已用每个字体自身渲染名字（所见即所得），无需额外预览；手输字体名易引入 CSS 无法识别的名称，故移除。
- **分语种字体（中/英/数字分别设置）**：字体设置新增「中文字体…/英文字体…/数字字体…」三类，与原有标题/正文/目录共六项。转换时对自解析路径（TXT/DOCX/RTF/MD/HTML）的正文按字符类别包裹 `<span class="t2e-cjk|t2e-latin|t2e-digit">`，`style.css` 为各类生成 `font-family`。用 class 选择器而非 `@font-face/unicode-range`（crengine 对后者支持不稳定）；未设置的类别继承正文字体，字符守恒。DOM 兜底路径保留原 HTML 不拆字。
- **「正则设置」改名「文本规则…」**（四字，更贴合章节正则/首行缩进/缩进步长的内容）；「恢复默认正则」从一级菜单合并进「章节标题正则…」下拉，作为一键复位项。
- **自定义样式梯度细化**：行高/段间距/字号缩放/字距的可选值加密（如行高 110~200 九档、段距 0~80 八档），便于墨水屏精确微调；单位为 0.01em/%。
- 新增 `test_script_fonts.lua`（34 项双解释器通过），更新 `test_menu.lua` / `test_menu_v240.lua` / `test_font_settings.lua` 断言；全套 28 测试套件通过。

## v2.4.0（2026-12-08）
- **一级菜单精简为三项**：`开始转换` / `排版设置…` / `正则设置…`（原 6 项平铺至此归为两类）。
- **排版设置** 下含 **样式设置**（4 套预设 + 自定义参数）与 **字体设置**（标题/正文/目录三类字体），职责分离：预设只管排版参数，字体独立管理、所见即所得。
- **正则设置** 下含 **章节标题正则… / 恢复默认正则 / 首行缩进… / 缩进步长（空格数）…**。TXT 转换常用的首行缩进与缩进步长归入此类。
- **章节正则改为引导式下拉**：内置默认（稳健识别，推荐）+ 常用模板（第N章/第N回/卷部/数字章/英文 Chapter/序号【N】/含“第”的章卷回部篇节）点选即保存，末项保留「手动输入自定义正则…」；「示例」提示与下拉模板共用同一张表，文案单一来源。
- **首行缩进改为引导式下拉且真正生效**：旧 `txt2epub_indent`（CSS 长度字符串）为失效死代码；新增全局 `txt2epub_text_indent`（0.01em），`get_style()` 覆盖到 `text_indent` 并烘焙进 `style.css` 的 `p{text-indent}`；下拉含「跟随预设（默认）」+ 常用缩进字数 + 手动输入，作用于所有预设，从自定义参数中移除以免双来源。
- 新增 `test_menu_v240.lua`（27 项）；更新 `test_menu.lua` / `test_font_settings.lua` 断言；全套 27 测试套件通过（`test_runtime` 7 项为既有 mock 时序基线，与本轮无关）。

## v2.3.0（2026-12-08）
- **字体设置重构**：原「排版预设…」与「正文字体…」合并为单一「**字体设置…**」入口。四类预设（紧凑/标准/宽松/自定义）只管排版参数（紧凑/标准/宽松用推荐值，自定义专门调行高/段间距/缩进/字号/字距/两端对齐）；三类字体（**标题/正文/目录**）改为全局统一设置，不随预设切换。
- **三类字体各自生效**：converter 样式系统新增 `font_title`/`font_body`/`font_toc`，`build_style_css` 为正文与章节标题分别生成 `font-family`，书名页标题用标题字体，`build_nav` 注入目录字体；标题/目录未单独设时回退到正文字体。旧单一 `txt2epub_font` 键自动兼容为正文。
- **字体列表所见即所得**：每个字体项带 `font_func`（`Font:getFace(path, size)`），KOReader TouchMenu 用它把字体名以该字体自身渲染显示（与官方字体选择器同款机制），便于直观挑选；附「预览当前字体…」大字样例与「手动输入字体名…」。
- 新增 `test_font_settings.lua`（47 项双解释器通过），更新 `test_menu.lua` 断言；全套测试通过。

## v2.2.1（2026-12-07）
- **修复目录诊断日志误报**：真机一本 1154 章 EPUB 转换成功、TOC 1155 条且标题带 `lv-1` 层级，日志却误报「正文未识别到章节标题，目录已按分片逐条生成（无语义层级）」。根因是 v2.2.0 有完整 TOC 时跳过 resplit，`detected_titles` 恒为 0，旧判定只看该字段即误报。
- **方案**：新增纯函数 `Converter.toc_diagnostic(stats)`，有权威 TOC（`streamed` 且 TOC>1）时输出「目录沿用阅读器权威 TOC（N 条，含语义层级）」，无 TOC 且未识别标题才提示分片兜底；main.lua 复用该函数。纯日志逻辑，不动转换结果。
- 新增 `test_fixes_v2111.lua`（13 项双解释器通过），全套测试通过。

## v2.2.0（2026-12-07）
- **修复超长 EPUB / 有 TOC 的 DOM 兜底格式转换时 OOM 被 `Killed`、UI 卡死导致 Kindle 重启**：真机对一本数百章的 EPUB 重复转换，日志停在「开始生成 EPUB」后 `crash.log` 以 `Killed`（内核 OOM killer）结束。
- **根因**：`build_epub_from_document` 在阶段 1 就把**全书每章正文 HTML 一次性取回驻留**，随后即便有完整 TOC 仍**无条件**跑重量级 `resplit_chapters_by_heading`（`html_to_blocks` 把全书展开成 blocks 副本），内存峰值达全书正文数倍；阶段 1 的全量 `get_html` 循环还没有 `yield`，UI 长时间冻结。
- **方案**：① 有完整 TOC 时改为**惰性流式**——章节只存 xpointer 区间，写盘时逐章 `get_html → 写盘 → 立即释放`，内存峰值恒为单章正文（实测 800 章正文驻留由 ~9MB 降至逐章释放）；② 重量级 resplit 仅在**无 TOC**（.doc/.rtf/.fb2 需从正文恢复标题）时运行，有 TOC 直接以权威目录为准跳过；③ 可见字符体检改为 emit 时逐章累加；④ 书名页去重只探测书首、不触发全书下载；⑤ 每章/每分片都 `on_yield`，杜绝冻结。
- **不损失功能**：目录/标题/书名页去重/空书体检/无 TOC 重切全部保留；新增 `test_fixes_v2110.lua`（23 项双解释器通过，验证惰性取回、逐章释放、目录完整、500 章正文不丢、yield 频率、去重、无 TOC 回退），全套 24 测试套件通过。
- `stats` 新增 `streamed` 诊断字段；其余格式路径与输出名契约不变。

## v2.1.9（2026-12-05）
- **`.epub` 重复转换不再弹确认框、自动去重目录**：旧版对 `.epub` 源先弹「重复转换」确认，并另存 `xxx_epub.epub`，且 KOReader DOM 把源 EPUB 自带的书名页（`<h1 class="book-title">`）当成正文首章取回、写盘时又新加一张书名页 → 目录出现两个「书名」。
- **方案**：① `convert()` 移除 `.epub` 重复转换确认框，直接进入 DOM 转换；② `build_epub_from_document` 新增 `opts.from_epub`，剔除旧书名页章节（保留新生成的一张），stats 增加 `dedup_title_pages` 诊断字段；③ `_convert_document` 对 `.epub` 输出已存在时自动覆盖 `xxx_epub.epub`，**不覆盖源文件**。
- 输出名契约不变（`book.epub → book_epub.epub`），其余格式（.doc/.fb2 等）行为不变。新增 `test_fixes_v219.lua`（16 项双解释器通过），并更新 `test_routing` / `test_fixes_v214` 旧断言以匹配新行为。

## v2.1.8（2026-11-18）
- **修复 `big_novel.docx` 目录「卷」不折叠**：该文件的「第X卷」与「第X章」同为 `Heading1`、`第X节` 为 `Heading2`，旧逻辑只按样式定层级导致卷章平铺。
- **方案**：`build_epub_from_paragraphs` 入口新增 `refine_heading_levels`，**保守触发**——仅当文本层级种类多于样式层级种类时，按「卷/部/册/篇=0、章/回=1、节/集/幕=2」重分级。big_novel 触发（3卷/305章/60节三级折叠），long_chapter（H1/H2/H3）、markup `<hN>`、无章节字样的文档均不触发、零影响。
- 真机日志新增「目录层级精修」诊断行；新增 `test_fixes_v218.lua`（26 项双解释器通过）。
- **打包**：zip 解压即得 `txt2epub.koplugin/` 文件夹，可整目录拷入 `plugins/`。

## v2.1.7（2026-11-18）
- **根治 big_novel.docx / long_chapter.docx 的 `Killed`（OOM）崩溃**：真机新日志无 `ffi.load: z` 仍崩，推翻 v2.1.6 的 FFI 判断。真凶是旧 docx 流程「先全解压成 2.8MB 字符串→再解析成 7000+ 段落表」的**瞬时内存尖峰**（GC 前 ~18MB RSS），叠加 KOReader 已渲染 DOM 的 28–30MB 高基线堆触发内核 OOM。
- **方案**（功能零损失，段落逐段验证一致）：`inflate.lua` 新增 `raw_stream`（边解压边回调，保留 `raw` API）；`docx.lua` 新增增量解析器 `make_stream_parser`，解压即解析、凑成 `<w:p>` 立即 emit 丢弃源文本。瞬时堆 9.6→3.8MB、RSS 18→13.7MB、单次最大分配 2.8MB→32KB。
- 顺带消除同类瞬时大分配：`rtf.lua` 逐字节建表改整段切片（2.4MB RTF RSS 39.8→25.9MB）；TXT `emit` 先估算再分片，不再先拼整章大串。DOM 兜底路径因可能改变章节数/目录，遵循「不损失功能」未改。
- 新增 `test_fixes_v217.lua`（20 项双解释器通过）。

## v2.1.6（2026-11-17）
- **RTF 目录不全/乱码截断**：KOReader RTF 渲染器无法解析负数 `\u` 转义，DOM 只返回前 968 字符。新增 `rtf.lua` 自解析源文件（负数 `\u`+65536、`\ucN`、`\par`、`\b`、`\'XX`、过滤忽略组），坏码点降级 U+FFFD 占位符；`.rtf` 走独立流水线。真机验证目录完整、`garbled=0`。
- **移除 FFI 快路径 + 解压熔断**：当时判断 FFI zlib 是崩溃根因（后经 v2.1.7 推翻，FFI 非根因）。移除 FFI、回归纯 Lua 解压并加输出总量/迭代次数熔断——作为安全加固予以保留（坏流只报友好错误，绝不拖崩）。各转换入口转换前两轮全量 GC。

## v2.1.5（2026-11-17）
- **压缩 docx 转换必崩（OOM）**：旧纯 Lua inflate 逐字节处理 2.8MB XML 在 Kindle 上 CPU/内存爆炸。本轮引入 FFI zlib 快路径（后被 v2.1.6/v2.1.7 移除/推翻）+ 优化纯 Lua 回退；两条路径与系统 unzip 逐字节一致。
- **体积**：`gbk.lua` 码表改 base64 惰性解码，62KB→27KB。
- **标题标点清理**：`tidy_chapter_punct` 把「第X章/卷」与标题间标点换成单空格，成对括号与全角空格保留。
- **损坏 docx 友好提示**：新增 `_friendly_error`，弹简明中文提示，技术细节写日志。
- **DOM 兜底乱码清洗**：多次解码 HTML 实体、降重实体、`sanitize_garbled_text` 清除乱码字符区。
- testfiles 8 个有效 docx 补「测试文件规格」头与「正文结束·核对标记」，heading 数不变。新增 `test_fixes_v215.lua`（21 项）。

## v2.1.4（2026-11-17）
- **GBK 无 iconv 设备丢目录/正文**：新增纯 Lua `gbk.lua`（GB2312→UTF-8 码表，零外部依赖），iconv 失败时回退。
- **内联标签 HTML 无目录**：解析无 heading 时复用正文标题恢复逻辑。
- **TXT 超长单行空目录**：indent 模式对 >512 字节行按 UTF-8 边界拆段分片。
- **EPUB 重复转换防嵌套**：对 `.epub` 转换先弹确认框。
- **DOCX/Markdown 转换前防御性全量 GC**，并记录堆占用到日志。新增 `test_fixes_v214.lua`（9 项）。

## v2.1.3（2026-11-16）
- **静默正文丢失**：TXT 全文无标题、末尾无空行时 `flush_into(leading)` 漏收尾，744KB 正文只剩空章。循环结束后补一次 flush。新增 `test_notitle_flush.lua`（18 项，中文字符守恒验证，不依赖目录条数）。
- 全量自测补强：双编译器语法检查、跨模块调用核对、EPUB XML 良构性、正文守恒指纹。

## v2.1.2（2026-11-15）
- **同名不同格式输出互相覆盖**：输出名加格式标记（`_txt`/`_docx`/`_html`/`_md`/`_doc`）。
- **超长章拆分不足**：emit 按段落实际输出开销（含 `<p>` 包装约 64 字节/段）估算累加，单章严格 <256KB。
- **TXT 目录不折叠**：`close_current()` 沿用 `current.level`（卷0/章1/节2），不再硬编码 0。
- **连续转换崩溃**：收尾双重 GC、断开协程/结果引用、`release_lines()` 无条件清缓存。新增 `test_v212.lua`（31 项）。

## v2.1.1（2026-11-15）
- **大 docx「目录不全（9 章）」+ OOM**：真机 Word 标题样式丢失、`heading=0`。新增 `Converter.recover_docx_headings()`：样式标题为 0 或文本候选 > 样式×2 时，从短段落 + `is_chapter_title` 恢复标题，层级用 `title_level`。`emit()` 改为按字节估算直接分片、每片进目录。从「9 章/nav 1 条」恢复为「367 章/nav 367 条三级目录」。新增日志「Word 标题体检」行、`test_docx_notoc.lua`（45 项）。
- **解码临时文件健壮性**：`_decode_tmp` 判空即删、回退原始字节流式读；`release_lines()` 清理临时文件污染。

## v2.1.0（2026-11-15）
- **`.doc` 无目录真因**：363 个标题用 U+3000 全角空格，后缀校验只认 ASCII 空白/标点全部漏判。新增 `normalize_title_ws()` / `is_title_separator()`，所有硬切分片都进目录。
- **`.docx` 被 Killed 真因**：`bxor` 逐位 32 次循环 + 幂运算，2.8MB 要跑上亿次级。改用 `bit.bxor`/`bit32.bxor`，否则 16×16 查表。2.8MB STORED docx：LuaJIT 2.02s→0.36s、Lua 5.3 14.82s→0.70s。
- **新增 Markdown/HTML 自解析**（`markup.lua`）；与 docx 统一走 `build_epub_from_paragraphs`。
- 发布包改为含顶层 `txt2epub.koplugin/`；插件文件增至 8 个。新增 `test_dom_unicode.lua`（42 项）、`test_markup.lua`（40 项）。

## v2.0.1（2026-11-15）
- **大 `.doc`「有正文、无目录」**：Word 标题样式经 CreDocument 渲染后只是 `<p>`、`getToc()` 为 0。新增 DOM 正文标题识别 + 重切分：`html_to_blocks()` 块拆分、复用 `title_level()`、`resplit_chapters_by_heading()`、`nest_toc()` 多级嵌套；`sanitize_document_html()` 全局剥离 html/body/style/script。仅当重切后章节更多才替换。新增 `test_dom_toc.lua`（41 项）。

## v2.0.0（2026-11-14）
- **统一入口**：用户只需打开文档→点转换。`.txt` 标题/缩进识别；`.docx` 自解析 OOXML；`.doc`/RTF/FB2/EPUB/HTML 走 DOM 兜底、空结果体检。
- 曾尝试让 docx 走 DOM 失败（getToc 1 条、末章只返单节点），回归自解析。
- 新增 `inflate.lua`：纯 Lua raw DEFLATE 解压器（canonical Huffman + LZ77，32KB 窗口，兼容 Lua 5.1/5.3/LuaJIT），不依赖设备 zlib/ffi。
- 大文件压测后修正 3 个隐患：`utf8.char` 在 LuaJIT 崩溃→纯 Lua 码点解码；DOM TOC 字段映射错误（`title/page/depth/xpointer`）；单段超长绕过 256KB 切分。畸形 docx 健壮性。新增 `test_docapi.lua`、`test_regress.lua`、`test_inflate.lua`。

## v1.0.1（2026-11-14）
- **「开始转换」按钮变灰**：按钮始终可点，源判定移入 `convert()`，源文件不可用时弹文件选择器。新增 `test_picker.lua`。

## v1.0.0（2026-11-05）
首个公开发布版本：TXT/Word(.docx)→EPUB 一键转换；卷/章/节多级目录（EPUB3 nav + EPUB2 ncx）；排版预设与本地字体；超长章切分；纯 Lua 流式实现、内存有界。
