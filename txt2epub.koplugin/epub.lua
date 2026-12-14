-- epub.lua
-- 纯 Lua EPUB 读取器（Lua 5.1 / LuaJIT，KOReader 环境）。
-- 职责：把 EPUB 解析为 azw3.build 需要的章节结构 {{title, paras}, ...}。
--   EPUB 本质是 ZIP：本模块解析 central directory，用 inflate.raw 解压 deflate 条目，
--   再按 OPF spine 顺序读取 XHTML，提取 <h1..h6> 作为标题、<p> 等块作为段落。
-- 依赖：inflate.lua（同目录，raw deflate 解压）。
--
-- 设计取舍：不做完整 XHTML/CSS 渲染，只抽取可读文本流——AZW3 写入器会重新排版，
-- 因此样式、图片、脚注等不保留；这与 TXT→AZW3 的既有语义一致（纯文本重排）。

local inflate = require("inflate")

local M = {}

local sub, byte, floor = string.sub, string.byte, math.floor

-- 小端读取（ZIP 全为 little-endian）
local function u16(s, p) return byte(s, p) + byte(s, p + 1) * 256 end
local function u32(s, p)
    return byte(s, p) + byte(s, p + 1) * 256
        + byte(s, p + 2) * 65536 + byte(s, p + 3) * 16777216
end

------------------------------------------------------------------------
-- ZIP central directory 解析
--   返回 entries = { {name, method, csize, usize, local_off}, ... }
------------------------------------------------------------------------
local function read_zip_entries(data)
    local n = #data
    -- 找 EOCD 签名 PK\x05\x06，从尾部 22..65557 字节范围内搜索
    local search_start = math.max(1, n - 65557)
    local eocd = nil
    local i = n - 21
    while i >= search_start do
        if byte(data, i) == 0x50 and byte(data, i + 1) == 0x4b
           and byte(data, i + 2) == 0x05 and byte(data, i + 3) == 0x06 then
            eocd = i
            break
        end
        i = i - 1
    end
    if not eocd then return nil, "未找到 ZIP 结束记录（不是有效的 EPUB/ZIP）" end
    local total = u16(data, eocd + 10)
    local cd_off = u32(data, eocd + 16)
    local entries = {}
    local p = cd_off + 1  -- Lua 1-based
    for _ = 1, total do
        if byte(data, p) ~= 0x50 or byte(data, p + 1) ~= 0x4b
           or byte(data, p + 2) ~= 0x01 or byte(data, p + 3) ~= 0x02 then
            return nil, "ZIP 中央目录条目签名错误"
        end
        -- p 为 1-based 条目起点；下列偏移 k 为 ZIP 规范中相对条目起点的 0-based 偏移，
        -- 故取 p + k（u16/u32 内部按 1-based 读）。
        local method  = u16(data, p + 10)
        local csize   = u32(data, p + 20)
        local usize   = u32(data, p + 24)
        local nlen    = u16(data, p + 28)
        local elen    = u16(data, p + 30)
        local clen    = u16(data, p + 32)
        local loff    = u32(data, p + 42)
        local name    = sub(data, p + 46, p + 45 + nlen)
        entries[#entries + 1] = {
            name = name, method = method, csize = csize,
            usize = usize, local_off = loff,
        }
        p = p + 46 + nlen + elen + clen
    end
    return entries
end

-- 读取并解压某个 ZIP 条目
local function read_entry(data, e)
    -- local file header: 签名4 + 版本2 + 标志2 + 方法2 + 时间2 + 日期2
    --   + crc4 + csize4 + usize4 + nlen2 + elen2 => 固定 30 字节
    local p = e.local_off + 1
    if byte(data, p) ~= 0x50 or byte(data, p + 1) ~= 0x4b
       or byte(data, p + 2) ~= 0x03 or byte(data, p + 3) ~= 0x04 then
        return nil, "ZIP 本地头签名错误"
    end
    local nlen = u16(data, p + 26)
    local elen = u16(data, p + 28)
    local start = p + 30 + nlen + elen
    local comp = sub(data, start, start + e.csize - 1)
    if e.method == 0 then
        return comp
    elseif e.method == 8 then
        local out, err = inflate.raw(comp, e.usize)
        if not out then return nil, "解压失败：" .. tostring(err) end
        return out
    end
    return nil, "不支持的 ZIP 压缩方法：" .. tostring(e.method)
end

local function find_entry(entries, name)
    for _, e in ipairs(entries) do
        if e.name == name then return e end
    end
end

------------------------------------------------------------------------
-- XML 辅助
------------------------------------------------------------------------
local function attr(tag, name)
    -- 匹配 name='...' 或 name="..."
    return tag:match(name .. "%s*=%s*'([^']*)'")
        or tag:match(name .. '%s*=%s*"([^"]*)"')
end

local function entity_decode(s)
    s = s:gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&lt;", "<")
         :gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
    local function cp(u)
        if not u or u ~= u or u < 0 or u > 0x10FFFF
           or (u >= 0xD800 and u <= 0xDFFF) then return "\239\191\189" end
        -- UTF-8 编码
        if u < 0x80 then return string.char(u)
        elseif u < 0x800 then
            return string.char(0xC0 + floor(u / 64), 0x80 + u % 64)
        elseif u < 0x10000 then
            return string.char(0xE0 + floor(u / 4096),
                0x80 + floor(u / 64) % 64, 0x80 + u % 64)
        else
            return string.char(0xF0 + floor(u / 262144),
                0x80 + floor(u / 4096) % 64,
                0x80 + floor(u / 64) % 64, 0x80 + u % 64)
        end
    end
    s = s:gsub("&#x([%x]+);", function(h) return cp(tonumber(h, 16)) end)
    s = s:gsub("&#(%d+);", function(d) return cp(tonumber(d, 10)) end)
    return s
end

local function strip_tags(s)
    s = s:gsub("<[^>]*>", "")
    s = entity_decode(s)
    s = s:gsub("%s+", " ")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

------------------------------------------------------------------------
-- 解析 XHTML → {title=..., paras={...}}
--   h1..h6 作为章节标题；p/li/div/blockquote 作为段落。
------------------------------------------------------------------------
local function is_block_tag(name)
    return name == "p" or name == "li" or name == "div" or name == "blockquote"
        or name:match("^h%d$") ~= nil
end

local function parse_xhtml(html, fallback_title)
    local title = nil
    local paras = {}
    -- 去掉 style/script 内容，避免把 CSS 当正文
    html = html:gsub("<style.-></style>", ""):gsub("<script.-></script>", "")
    -- Lua pattern 不支持反向引用（</%2> 无效），改用线性标签扫描：
    --   记录当前块级标签的起始位置，遇到对应闭合标签时截取中间内容。
    --   <b>/<span> 等内联标签不作为块，留给 strip_tags 统一去除。
    local current = nil  -- {name=..., start=...}
    local function emit(inner)
        local t = strip_tags(inner)
        if t == "" then return end
        if current.name:match("^h%d$") then
            if not title then title = t end
        else
            paras[#paras + 1] = t
        end
    end
    for s, closing, tag, e in html:gmatch("()<([%/]?)([%a%d]+)[^>]*>()") do
        local name = tag:lower()
        if not is_block_tag(name) then
            -- self-closing 内联标签忽略
        elseif closing == "/" then
            if current and current.name == name then
                emit(html:sub(current.start, s - 1))
                current = nil
            end
        else
            -- 开始标签：自闭合形式（<p/>）直接跳过
            local whole = html:sub(s, e - 1)
            if not whole:match("/%s*>$") then
                if not current then current = { name = name, start = e } end
            end
        end
    end
    -- 兜底：没有任何块级标签时，整体去标签后按换行拆
    if #paras == 0 then
        local plain = strip_tags(html)
        for line in plain:gmatch("[^\r\n]+") do
            local t = line:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            if t ~= "" then paras[#paras + 1] = t end
        end
    end
    return { title = title or fallback_title or "", paras = paras }
end

------------------------------------------------------------------------
-- 主入口：M.parse(path) -> chapters, err
--   chapters = { {title=..., paras={...}}, ... }
------------------------------------------------------------------------
function M.parse(path)
    local f = io.open(path, "rb")
    if not f then return nil, "无法打开 EPUB：" .. tostring(path) end
    local data = f:read("*a")
    f:close()
    if not data or #data < 22 then return nil, "EPUB 文件为空或损坏" end

    local entries, err = read_zip_entries(data)
    if not entries then return nil, err end

    -- 1) container.xml → rootfile full-path
    local container = find_entry(entries, "META-INF/container.xml")
    if not container then return nil, "EPUB 缺少 META-INF/container.xml" end
    local cxml, e1 = read_entry(data, container)
    if not cxml then return nil, e1 end
    local opf_path = cxml:match("full%-path%s*=%s*'([^']*)'")
        or cxml:match('full%-path%s*=%s*"([^"]*)"')
    if not opf_path then return nil, "container.xml 未指定 OPF 路径" end

    -- 2) OPF → manifest(id->href) + spine(idref 顺序) + 书名
    local opf_e = find_entry(entries, opf_path)
    if not opf_e then return nil, "EPUB 缺少 OPF：" .. opf_path end
    local opf, e2 = read_entry(data, opf_e)
    if not opf then return nil, e2 end
    local book_title = opf:match("<dc:title[^>]*>(.-)</dc:title>")
        or opf:match("<title[^>]*>(.-)</title>")
    if book_title then book_title = strip_tags(book_title) end

    local base = opf_path:match("^(.*)/[^/]*$") or ""
    local manifest = {}
    for id, href in opf:gmatch("<item%s+[^>]-id%s*=%s*'([^']*)'[^>]-href%s*=%s*'([^']*)'") do
        manifest[id] = href
    end
    for id, href in opf:gmatch('<item%s+[^>]-id%s*=%s*"([^"]*)"[^>]-href%s*=%s*"([^"]*)"') do
        manifest[id] = href
    end
    -- 兼容属性顺序调换（href 在 id 之前）
    for tag in opf:gmatch("<item%s+[^>]*/?>") do
        local id = attr(tag, "id")
        local href = attr(tag, "href")
        if id and href then manifest[id] = href end
    end

    local idrefs = {}
    local seen_ref = {}
    local function add_ref(idref)
        if idref and not seen_ref[idref] then
            seen_ref[idref] = true
            idrefs[#idrefs + 1] = idref
        end
    end
    for tag in opf:gmatch("<itemref%s+[^>]*/?>") do
        add_ref(attr(tag, "idref"))
    end
    if #idrefs == 0 then return nil, "OPF 中未找到 spine（itemref）" end

    -- 3) 按 spine 顺序读取 XHTML
    local chapters = {}
    for _, idref in ipairs(idrefs) do
        local href = manifest[idref]
        if href then
            local full = (base ~= "" and (base .. "/" .. href) or href)
            -- 去掉 fragment (#anchor)
            full = full:gsub("#.*$", "")
            local xe = find_entry(entries, full)
            if xe then
                local html, e3 = read_entry(data, xe)
                if html then
                    local ch = parse_xhtml(html, "章节 " .. #chapters + 1)
                    if #ch.paras > 0 then
                        chapters[#chapters + 1] = ch
                    end
                end
            end
        end
    end
    if #chapters == 0 then return nil, "未能从 EPUB 提取到任何正文段落" end
    if not book_title or book_title == "" then book_title = nil end
    return chapters, nil, book_title
end

return M
