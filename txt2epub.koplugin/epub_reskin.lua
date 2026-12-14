-- epub_reskin.lua
-- 仅为 AZW3 转换服务：读取源 EPUB，做两项"转换前准备"，输出一份临时 EPUB 供 boko 转换。
--   1) 覆盖 CSS 与 XHTML 内联 style 里的 font-family（样式来源=排版设置时）
--   2) 确保 OPF 有作者（无作者时写 txt2epub）
-- 封面不注入任何图片：沿用源 EPUB 自身的封面，boko 原样保留为纯文字/原书封面。
--
-- 性能（v3.4）：流式读取。v3.3 用 f:read("*a") 把整个 EPUB 载入内存（Lua 字符串约膨胀 4x，
-- 1500 章 9MB 书即占 40MB 峰值、14s）。v3.4 改为：只读文件尾的中央目录（几十 KB），
-- 再按 local_off 逐条 seek+read 当前条目；每条处理完即可释放，峰值内存与书大小解耦。
-- 另提供 M.needs_reskin()：默认"沿用 EPUB 样式 + 源已有作者"时直接跳过整个 reskin，
-- boko 直接用源文件，彻底消除不必要的 15s/40MB 开销。
--
-- 复用策略：
--   * ZIP 读取：本模块内实现（epub.lua 的 read_zip_entries/read_entry 为 local，不导出）
--   * ZIP 写出：复用 converter.lua 的 Converter.ZipWriter（纯 Lua，Store 模式，无外部依赖）
--   * deflate 解压：复用 inflate.lua 的 raw()
--
-- 运行环境：KOReader（LuaJIT / Lua 5.1）。全部逻辑有 pcall 守护，失败返回 nil,err。

local inflate = require("inflate")
local Converter = require("converter")

local byte, sub = string.byte, string.sub

-- ZIP 字段为小端序
local function u16(s, p) return byte(s, p) + byte(s, p + 1) * 256 end
local function u32(s, p)
    return byte(s, p) + byte(s, p + 1) * 256
        + byte(s, p + 2) * 65536 + byte(s, p + 3) * 16777216
end

-- 解析 ZIP 中央目录（从文件尾读，不载入全文），返回 { {name, method, csize, usize, local_off}, ... }
local function read_zip_entries(fh)
    local size = fh:seek("end")
    local tail_len = math.min(size, 65557)
    fh:seek("set", size - tail_len)
    local tail = fh:read(tail_len)
    if not tail then return nil, "读取 ZIP 尾部失败" end
    -- EOCD 签名 PK\x05\x06，在 tail 中从后往前找
    local eocd
    local i = #tail - 21
    while i >= 1 do
        if byte(tail, i) == 0x50 and byte(tail, i + 1) == 0x4b
           and byte(tail, i + 2) == 0x05 and byte(tail, i + 3) == 0x06 then
            eocd = i
            break
        end
        i = i - 1
    end
    if not eocd then return nil, "未找到 ZIP 结束记录" end
    local total = u16(tail, eocd + 10)
    local cd_off = u32(tail, eocd + 16)
    if total == 0 then return {}, nil end
    -- 中央目录可能较大（1500 章约 200KB），但远小于整书，单独读入
    fh:seek("set", cd_off)
    local cd = fh:read(size - cd_off)
    if not cd then return nil, "读取中央目录失败" end
    local entries = {}
    local p = 1
    for _ = 1, total do
        if byte(cd, p) ~= 0x50 or byte(cd, p + 1) ~= 0x4b
           or byte(cd, p + 2) ~= 0x01 or byte(cd, p + 3) ~= 0x02 then
            return nil, "ZIP 中央目录签名错误"
        end
        local method = u16(cd, p + 10)
        local csize  = u32(cd, p + 20)
        local usize  = u32(cd, p + 24)
        local nlen   = u16(cd, p + 28)
        local elen   = u16(cd, p + 30)
        local clen   = u16(cd, p + 32)
        local loff   = u32(cd, p + 42)
        local name   = sub(cd, p + 46, p + 45 + nlen)
        entries[#entries + 1] = {
            name = name, method = method, csize = csize,
            usize = usize, local_off = loff,
        }
        p = p + 46 + nlen + elen + clen
    end
    return entries
end

-- 读取并解压一个 ZIP 条目（按 local_off 精确 seek，只读该条目的压缩数据）
local function read_entry(fh, e)
    fh:seek("set", e.local_off)
    local head = fh:read(30)
    if not head or byte(head, 1) ~= 0x50 or byte(head, 2) ~= 0x4b
       or byte(head, 3) ~= 0x03 or byte(head, 4) ~= 0x04 then
        return nil, "ZIP 本地头签名错误"
    end
    local nlen = u16(head, 27)
    local elen = u16(head, 29)
    fh:seek("cur", nlen + elen)
    local comp = fh:read(e.csize)
    if not comp or #comp ~= e.csize then return nil, "读取条目数据失败" end
    if e.method == 0 then
        return comp
    elseif e.method == 8 then
        local out, err = inflate.raw(comp, e.usize)
        if not out then return nil, "解压失败：" .. tostring(err) end
        return out
    end
    return nil, "不支持的 ZIP 方法：" .. tostring(e.method)
end

-- 只读 OPF 判断是否有有效作者（不读正文条目，极轻量）
local function opf_has_author(fh, entries)
    for _, e in ipairs(entries) do
        if e.name:lower():match("%.opf$") then
            local opf, err = read_entry(fh, e)
            if not opf then return false, err end
            local has = false
            opf:gsub("(<dc:creator[^>]*>)(.-)(</dc:creator>)", function(_, inner)
                local v = inner:gsub("^%s+", ""):gsub("%s+$", "")
                if v ~= "" and v:lower() ~= "unknown" then has = true end
            end)
            return has, nil
        end
    end
    return false, "未找到 OPF"
end

-- 把字体名转成 CSS font-family 值：去掉引号/反斜杠，空则返回 nil（表示不覆盖）
local function clean_font(name)
    if not name then return nil end
    name = tostring(name):gsub("^%s+", ""):gsub("%s+$", "")
    name = name:gsub("[\"']", ""):gsub("\\", "")
    if name == "" then return nil end
    return name
end

-- 覆盖 font-family 声明；只替换属性值，不动其他任何规则。
-- 同时用于外观 CSS 文件与 XHTML 内联 style（书名页标题、目录项的 font-family 走 inline）。
-- 处理带引号族名（"FZLiBian", serif）与裸族名（FZLiBian, serif）两种写法。
local function reskin_font(text, font)
    local out = text:gsub("font%-family%s*:%s*\"[^\"]*\"%s*,?%s*[%w%-]*", "font-family: " .. font)
    out = out:gsub("font%-family%s*:%s*'[^']*'%s*,?%s*[%w%-]*", "font-family: " .. font)
    out = out:gsub("font%-family%s*:%s*[^;}\"']+", "font-family: " .. font)
    return out
end

-- 确保 OPF 里有作者：为空或 Unknown 时写入 fallback。
-- 返回 (新内容, 是否改动)。
local function ensure_author(opf, fallback)
    if not fallback or fallback == "" then return opf, false end
    local changed = false
    local out = opf:gsub("(<dc:creator[^>]*>)(.-)(</dc:creator>)", function(open, inner, close)
        local v = inner:gsub("^%s+", ""):gsub("%s+$", "")
        if v == "" or v:lower() == "unknown" then
            changed = true
            return open .. fallback .. close
        end
        return open .. inner .. close
    end)
    if not out:find("<dc:creator", 1, true) then
        local inserted
        out, inserted = out:gsub("(</dc:title>)", "%1<dc:creator>" .. fallback .. "</dc:creator>", 1)
        if inserted > 0 then changed = true end
    end
    return out, changed
end

local M = {}

-- M.needs_reskin(src_epub, opts) -> boolean
-- 快速判断"是否真的需要重打包"：
--   * 需要覆盖字体（opts.font 非空）→ 需要
--   * 需要补作者（opts.author_fallback 非空）且源 OPF 无有效作者 → 需要
-- 都不满足 → 不需要，调用方可让 boko 直接用源文件（省去整本书的读取/重写）。
-- 失败一律返回 true（保守：宁可多做一次 reskin，也不漏改）。
function M.needs_reskin(src_epub, opts)
    local need, err = pcall(function()
        opts = opts or {}
        if clean_font(opts.font) then return true end
        local fallback = opts.author_fallback
        if not fallback or fallback == "" then return false end
        local fh = assert(io.open(src_epub, "rb"))
        local entries, eerr = read_zip_entries(fh)
        if not entries then error(eerr or "ZIP 解析失败") end
        local has_author = true -- 找不到 OPF 时保守按"有作者"处理
        for _, e in ipairs(entries) do
            if e.name:lower():match("%.opf$") then has_author = opf_has_author(fh, entries); break end
        end
        fh:close()
        return not has_author
    end)
    if not need then return true end
    return err == true
end

-- M.reskin(src_epub, out_epub, opts) -> true,err
-- opts.font        : 可选，字符串；覆盖 CSS 与 XHTML 内联 style 的 font-family
-- opts.author_fallback : 可选，字符串；当 EPUB 无有效作者时写入（如 "txt2epub"）
-- 封面不注入图片：源 EPUB 自带什么封面就保留什么。
function M.reskin(src_epub, out_epub, opts)
    local ok, err = pcall(function()
        opts = opts or {}
        local font = clean_font(opts.font)
        local author_fallback = opts.author_fallback
        if type(author_fallback) ~= "string" then author_fallback = nil end

        local fh = assert(io.open(src_epub, "rb"))
        local entries, eerr = read_zip_entries(fh)
        if not entries then error(eerr or "ZIP 解析失败") end

        local zip = Converter.ZipWriter:new(out_epub)
        for _, e in ipairs(entries) do
            local content = assert(read_entry(fh, e))
            local lname = e.name:lower()
            -- 覆盖字体：外部 CSS + XHTML 内联 style（书名页标题、目录项的 font-family 走 inline）
            if font and (lname:match("%.css$") or lname:match("%.xhtml$") or lname:match("%.html$")) then
                content = reskin_font(content, font)
            elseif lname:match("%.opf$") then
                if author_fallback then content = ensure_author(content, author_fallback) end
            end
            zip:add(e.name, content)
        end
        fh:close()
        zip:close()
    end)
    if ok then return true end
    return nil, err
end

return M
