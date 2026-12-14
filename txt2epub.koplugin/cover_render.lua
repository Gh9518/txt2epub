--[[
cover_render.lua — 在 KOReader 运行时把书名渲染成一张竖版封面 PNG。

背景：crengine 的用户字号 / Zoom 缩放会放大 em 与 px 文字封面，导致封面分页、
比例失调（真机 v2026.07 已证实）。图片封面作为单一图像块整体渲染，不随字号缩放，
且 boko 转 AZW3 时字节级保留（已实测 600x800 完整保留 + cover-image 标记）。

本模块提供 M.render(book_title, author, style) -> png字符串 | nil：
  * 白底竖版 600x800，书名居中大字 + 上下装饰线 + 底部固定声明，全部画进图片。
  * 全程 pcall：任何 KOReader API 缺失 / 渲染失败都返回 nil，
    由 converter.lua 自动降级回 CSS 文字封面（保持旧行为，绝不崩溃）。
  * 不常驻：仅在转换 EPUB / AZW3 封面时调用一次，用完即释放 BlitBuffer。

v3.7 诊断增强：
  * 通过 M.set_logger(fn) 注入日志回调（由 main.lua 的 _set_log 绑定 .txt2epub.log），
    每一步都记录成功/失败，真机一次即可定位降级点。
  * 兼容 KOReader 各版本的 API 差异：
    - blitbuffer 模块导出名 BlitBuffer / Blitbuffer 都接受；
    - PNG 写出以 ffi/png 的 encode(bb, path) 为主路径（KOReader 截图标准），
      再退到 bb:writePNG(path) / BlitBuffer.writePNG(bb, path)；
    - 颜色 newColor / 整数常量都兼容。
]]
local M = {}

local COVER_W, COVER_H = 600, 800

-- 日志回调（由 main.lua 注入，写 .txt2epub.log）。未注入时为 no-op。
local logger = nil
function M.set_logger(fn)
    logger = (type(fn) == "function") and fn or nil
end
local function log(msg)
    if logger then pcall(logger, "[封面] " .. tostring(msg)) end
end

-- 兼容 KOReader 各版本：blitbuffer 模块导出 BlitBuffer（大写 B）为主，Blitbuffer 为辅。
local function load_blitbuffer()
    local ok, mod = pcall(require, "ffi/blitbuffer")
    if not ok or type(mod) ~= "table" then error("require ffi/blitbuffer 失败") end
    local BB = mod.BlitBuffer or mod.Blitbuffer or mod
    if type(BB) ~= "table" or type(BB.new) ~= "function" then
        error("blitbuffer 模块无 new（导出名不匹配）")
    end
    return BB, mod
end

-- 按视觉字数给书名字号分档（与 converter.cover_title_font_size 一致）：短名更大、长名递减。
local function title_font_size(book_title)
    if not book_title or book_title == "" then return 56 end
    local units, i, n = 0, 1, #book_title
    while i <= n do
        local b = book_title:byte(i)
        if b < 0x80 then units = units + 0.5; i = i + 1
        elseif b < 0xE0 then units = units + 0.5; i = i + 2
        else units = units + 1; i = i + 3 end
    end
    if units <= 3 then return 96 end
    if units <= 6 then return 84 end
    if units <= 10 then return 72 end
    if units <= 14 then return 60 end
    if units <= 20 then return 50 end
    return 42
end

-- 把 UTF-8 字符串按显示宽度拆成若干行，单行不超过 max_width（像素）。
-- 中文按整字断行，英文/数字按字符断行；用 RenderText:sizeUtf8Text 量宽。
local function wrap_text(RenderText, face, text, max_width)
    local lines, cur = {}, ""
    local i, n = 1, #text
    while i <= n do
        local b = text:byte(i)
        local clen = (b < 0x80) and 1 or (b < 0xE0 and 2 or (b < 0xF0 and 3 or 4))
        local ch = text:sub(i, i + clen - 1)
        i = i + clen
        if ch == "\n" then
            lines[#lines + 1] = cur; cur = ""
        else
            local trial = cur .. ch
            local w = RenderText:sizeUtf8Text(0, false, face, trial, false, false).x
            if w > max_width and cur ~= "" then
                lines[#lines + 1] = cur; cur = ch
            else
                cur = trial
            end
        end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    if #lines == 0 then lines[1] = "" end
    return lines
end

-- 居中渲染一行；返回该行高度（y_top + y_bottom）供排版累加。
local function draw_centered(RenderText, bb, face, text, baseline, color, bold)
    local size = RenderText:sizeUtf8Text(0, false, face, text, false, bold)
    local x = math.floor((COVER_W - size.x) / 2)
    if x < 4 then x = 4 end
    RenderText:renderUtf8Text(bb, x, baseline, face, text, false, bold, color)
    return size.y_top + size.y_bottom
end

-- 把 BlitBuffer 编码为 PNG 文件。KOReader 各版本导出入口不一，按优先级尝试：
--   (a) ffi/png.encode(bb, path) —— KOReader 截图功能标准，最可靠；
--   (b) bb:writePNG(path)         —— 部分版本实例方法；
--   (c) BB.writePNG(bb, path)     —— 少数版本的静态写法；
--   (d) ffi/png.encode(bb) 返回字符串，自行写文件。
-- 返回 true/false。
local function write_png_file(BB, bb, path)
    local okp, Png = pcall(require, "ffi/png")
    -- (a) 标准：encode(bb, filename)
    if okp and type(Png) == "table" and type(Png.encode) == "function" then
        local ok = pcall(function() Png.encode(bb, path) end)
        log("writePNG(a) ffi/png.encode(bb,path)：" .. tostring(ok))
        if ok then
            local f = io.open(path, "rb")
            if f then local h = f:read(8); f:close()
                if h and h:sub(1, 4) == "\137PNG" then return true end
            end
        end
    else
        log("writePNG(a) ffi/png 不可用 ok=" .. tostring(okp))
    end
    -- (b) 实例方法 bb:writePNG(path)
    if type(bb.writePNG) == "function" then
        local ok = pcall(function() bb:writePNG(path) end)
        log("writePNG(b) bb:writePNG(path)：" .. tostring(ok))
        if ok then
            local f = io.open(path, "rb")
            if f then local h = f:read(8); f:close()
                if h and h:sub(1, 4) == "\137PNG" then return true end
            end
        end
    end
    -- (c) 静态方法 BB.writePNG(bb, path)
    if type(BB.writePNG) == "function" then
        local ok = pcall(function() BB.writePNG(bb, path) end)
        log("writePNG(c) BB.writePNG(bb,path)：" .. tostring(ok))
        if ok then
            local f = io.open(path, "rb")
            if f then local h = f:read(8); f:close()
                if h and h:sub(1, 4) == "\137PNG" then return true end
            end
        end
    end
    -- (d) encode(bb) 返回字符串
    if okp and type(Png) == "table" and type(Png.encode) == "function" then
        local ok, data = pcall(function() return Png.encode(bb) end)
        log("writePNG(d) encode(bb) 返回类型：" .. type(data) .. " 长度：" .. tostring(type(data) == "string" and #data or 0))
        if ok and type(data) == "string" and data:sub(1, 4) == "\137PNG" then
            local f = io.open(path, "wb")
            if f then f:write(data); f:close(); return true end
        end
    end
    return false
end

-- 主入口：成功返回 PNG 二进制字符串；失败返回 nil（调用方降级 CSS 封面）。
function M.render(book_title, author, style)
    log("=== 开始 PNG 封面渲染（600x800）===")
    local ok, result = pcall(function()
        -- 1) 依赖模块
        local BB = load_blitbuffer()
        local Font = require("ui/font")
        local RenderText = require("ui/rendertext")
        log("依赖模块加载成功（blitbuffer/font/rendertext）")

        -- 2) 选字体 face：优先用排版设置的标题字体，否则用默认衬线。
        local face = nil
        local want = nil
        if type(style) == "table" then want = style.font_title end
        log("标题字体 want=" .. tostring(want))
        if want and want ~= "" then
            local okc, cre = pcall(require, "ffi/credocument")
            if okc and cre and type(cre.getFontFaceFilenameAndFaceIndex) == "function" then
                local fn, idx = cre.getFontFaceFilenameAndFaceIndex(want)
                log("cre 解析字体：" .. tostring(fn) .. " idx=" .. tostring(idx))
                if fn then
                    local okf, f = pcall(function() return Font:getFace(fn, title_font_size(book_title), idx) end)
                    if okf and f then face = f; log("getFace(fn,size,idx) 成功") end
                end
            else
                log("cre.getFontFaceFilenameAndFaceIndex 不可用")
            end
        end
        if not face then
            local okf, f = pcall(function() return Font:getFace("cfont", title_font_size(book_title)) end)
            if okf and f then face = f; log('getFace("cfont",size) 成功') else log('getFace("cfont",size) 失败') end
        end
        if not face then error("无法获取字体 face") end

        -- 3) 创建离屏画布（RGB32 白底）。
        local bbType = BB.TYPE_BBRGB32 or BB.TYPE_BBRGB32
        if not bbType then error("无 TYPE_BBRGB32 常量") end
        local bb = BB.new(COVER_W, COVER_H, bbType)
        bb:fill(BB.COLOR_WHITE or 0xFFFFFFFF)
        local C_BLACK = BB.COLOR_BLACK or 0x000000FF
        local C_GRAY
        if type(BB.newColor) == "function" then
            local okc, c = pcall(function() return BB.newColor(0x88, 0x88, 0x88, 0xFF) end)
            if okc and c then C_GRAY = c end
        end
        if not C_GRAY then C_GRAY = 0x888888FF end
        log("画布创建成功 " .. COVER_W .. "x" .. COVER_H)

        -- 4) 顶部装饰线
        draw_centered(RenderText, bb, face, "◆ ◆ ◆", 90, C_GRAY, false)

        -- 5) 书名：按字数自适应字号，居中、自动换行，整体落在页面上部约 1/3~1/2。
        local lines = wrap_text(RenderText, face, book_title or "未命名", COVER_W - 80)
        local line_h = math.floor(title_font_size(book_title) * 1.35)
        local block_h = line_h * #lines
        local first_baseline = math.floor((COVER_H - block_h) / 2) + line_h - 8 + 40
        for i, line in ipairs(lines) do
            draw_centered(RenderText, bb, face, line, first_baseline + (i - 1) * line_h, C_BLACK, true)
        end
        log("书名渲染完成：" .. #lines .. " 行，字号=" .. title_font_size(book_title))

        -- 6) 书名下方细线
        local under_y = first_baseline + block_h + 30
        if under_y < COVER_H - 120 then
            draw_centered(RenderText, bb, face, "────────", under_y, C_GRAY, false)
        end

        -- 7) 底部固定声明
        local okf2, deco = pcall(function() return Font:getFace("cfont", 30) end)
        local decl_face = (okf2 and deco) or face
        draw_centered(RenderText, bb, decl_face, "TXT2EPUB · 排版精修版", COVER_H - 120, C_GRAY, false)
        if author and author ~= "" then
            draw_centered(RenderText, bb, decl_face, "作者：" .. author, COVER_H - 70, C_GRAY, false)
        end
        draw_centered(RenderText, bb, decl_face, "本文件由 TXT2EPUB 转换生成", COVER_H - 32, C_GRAY, false)

        -- 8) 编码为 PNG，写到临时文件再读回字节。
        local tmp = "/tmp/txt2epub_cover_" .. tostring(os.time()) .. "_" .. tostring(math.random(100000)) .. ".png"
        local wrote = write_png_file(BB, bb, tmp)
        pcall(function() bb:free() end)
        if not wrote then error("PNG 写出失败（所有方式均不可用）") end
        local fh = io.open(tmp, "rb")
        if not fh then error("读取封面 PNG 失败") end
        local data = fh:read("*a")
        fh:close()
        os.remove(tmp)
        if not data or #data < 8 then error("封面 PNG 为空") end
        log("PNG 渲染成功：" .. #data .. " 字节")
        return data
    end)
    if ok then
        return result
    end
    -- pcall 捕获到的错误：记录真实原因后降级 CSS 封面。
    log("PNG 渲染降级为 CSS 文字封面，原因：" .. tostring(result))
    return nil
end

return M
