-- _meta.lua
-- KOReader 插件元数据（name 由插件目录名 txt2epub 决定，无需在此重复声明）
return {
    fullname = "TXT2EPUB",
    description = "一键把 TXT / Word(.docx) / Markdown / HTML / RTF 转成带多级目录、排版精修的 EPUB，保存到原文件同目录；其他格式由已打开文档兜底。自解析源文件、流式低内存、支持中文标题识别与 GBK 解码。想调整排版：插件菜单「排版设置 › 样式设置」第一项选预设（标准/紧凑/宽松），其下微调项只覆盖改过的字段；字号/行高/段距/缩进/字距等都在那里改，改完重新转换即生效。详细历史见 CHANGELOG.md，使用说明见 README.md。",
    min_koreader_version = "2021.01",
}
