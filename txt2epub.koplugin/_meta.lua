-- _meta.lua
-- KOReader 插件元数据（name 由插件目录名 txt2epub 决定，无需在此重复声明）
return {
    fullname = "TXT2EPUB",
    description = "一键把 TXT / Word / Markdown / HTML / RTF 转成带多级目录和排版精修的 EPUB，保存到原文件同目录；其他格式由已打开文档兜底。「转换AZW3」用内置 boko 引擎把 EPUB 转为 Kindle 原生 AZW3，样式字体沿用源 EPUB。菜单：转换EPUB / 排版设置 / 转换AZW3。排版设置可选预设与微调、标题/目录/正文字体；封面固定大小、不随字号缩放。使用见 README.md，版本见 CHANGELOG.md。",
    min_koreader_version = "2021.01",
}
