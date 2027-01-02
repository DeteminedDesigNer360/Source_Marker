--[[
  source-markers.lua —— mpv 播放头标记插件（与 Premiere「Source Marker」面板互通）

  做标记：在播放头位置记录 时间戳 / 颜色 / 正文，可列表查看、跳转、导入导出。
  导出文件直接喂给 Pr 的 CEP 面板「导入标记」（CSV/JSON/SRT，颜色为 Pr 标记色索引）。

  安装（便携 mpv）：把本文件放到
      <mpv>\portable_config\scripts\source-markers.lua
  或启动时：  mpv --script=source-markers.lua

  P39 三态（2027-01-01）：默认 = 只读（能浏览 / 导入导出；写操作拦截并提示）；F10 = 标记模式（可写；
  Pr 源监视器键位）；编辑态 = 一条标记的编辑框（F10 内：双击时间轴盾形，或同帧按 M）。随时按 F1 看帮助。
  只读默认键位：
      F1              帮助浮窗（列出全部快捷键）
      F2              可点击的按钮面板（鼠标党入口，可一直留着）
      F10             进入标记模式（默认每次启动都是只读；右下角有「只读」标）
      Ctrl+0 .. 7     设定当前颜色（对应 Pr 标记色 0..7：绿/红/紫/橙/黄/白/蓝/青；只读下拦截）
      Ctrl+l          显示 / 隐藏标记列表
      Alt+n / Alt+p   跳到下一个 / 上一个标记
      Alt+g           按序号跳转
      Ctrl+e          直接导出标记（覆盖同名文件，不弹框）
    Ctrl+Shift+e    直接导出标记并带时间戳（另存为迭代，不覆盖）
    Ctrl+Alt+e    导出标记到指定路径（弹输入框）
      Ctrl+i          导入（CSV / TSV / JSON / SRT）
  （原 Ctrl+m / Alt+m / Alt+e / Ctrl+DEL 已清掉：写操作只在 F10 标记模式 / 面板上）
  标记模式（F10）键位：M 打标记 · Shift+M 下一个 · Ctrl+Shift+M 上一个 · Del 删除最近 · Enter 从入点播放
      I / O 设入点 / 出点 · Shift+I / Shift+O 转到入点 / 出点 · Ctrl+Shift+I / Ctrl+Shift+O 清除入点 / 出点
      Ctrl+Shift+X 清除入点+出点 · Ctrl+Alt+M 清除所选标记 · 方向键 = mpv 默认跳转
  编辑态：, . / ←→ 挪 ±1 帧 · [ ] / Shift+←→ 挪 ±10 帧 · 0–7 改色 · T 改正文 · Del 删这条 · Enter 完成 · ESC 取消（回滚）

  关于 name 列：列按格式 v1 保留在表头里，但内容留空。
  Pr 面板的标记名只取「备注/comment 列」，name 列整列忽略，所以本插件不再生成 M01/M02 之类的
  占位名；用户输入一律进 comment。自动保存的 *.mpv-autosave.json 会带隐藏属性，避免误删误改。

  可在 mpv.conf 里改路径与行为，例如：
      script-opts=source-markers-sidecar=yes
      script-opts=source-markers-time_format=ms       # ms（默认）| ff | sec | auto
      script-opts=source-markers-default_color=0      # 0..7（0 = 绿，与 Pr 的默认标记色一致）
      script-opts=source-markers-dir=~~home/markers   # sidecar=no / 流输入时的目录
      script-opts=source-markers-csv_bom=no           # 导出 CSV 不带 BOM
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local opts = require 'mp.options'

-- Lua 5.1 / 5.2 兼容
local unpack = table.unpack or unpack

-- 播放器内输入框：mpv ≥0.38 提供 mp.input 模块，但它是 require 进来的，不挂在 mp 表上
-- （实测 0.36 与 0.41：mp.input == nil，require 'mp.input' 才拿得到）
local input = nil
do
    local ok, mod = pcall(require, 'mp.input')
    if ok and type(mod) == 'table' and type(mod.get) == 'function' then input = mod end
end

local o = {
    sidecar = true,            -- 与视频同名的 .mpv-autosave.json 自动保存
    hide_sidecar = true,       -- 把自动保存的 .mpv-autosave.json 设成隐藏文件（Windows；防误删/误改）
    dir = '~~home/markers',    -- sidecar=false 时的存放目录
    default_color = 0,         -- 默认当前颜色（0 = 绿；与 Pr 的默认标记色一致）
    time_format = 'ms',        -- ms（规范默认）| ff | sec | auto
    csv_bom = true,            -- 导出 CSV 是否带 UTF-8 BOM（Excel 友好）
    import_mode = 'replace',   -- replace | append
    overlay = true,            -- 打标记时是否顺带显示列表
    overlay_x = 40,
    overlay_y = 50,
    overlay_size = 22,
    overlay_limit = 18,
    panel = false,             -- 首次启动是否显示按钮面板；之后以 F2 的选择为准（存在界面状态文件里）
    panel_anchor = 'bottom-left', -- bottom-left | top-left | top-right | bottom-right
    panel_x = 40,              -- 面板左右留白
    panel_bottom = 0,          -- 距底部像素；0 = 自动（抬到 mpv 进度条上方）
    hint = true,               -- 首次打开素材时提示「F1 帮助 / F2 按钮面板」
    hr_seek = true,            -- 跳转是否帧精确（false 时按关键帧跳）
    nearest_window = 1.0,      -- 「最近标记」的判定半径（秒）；超出就提示附近没有（见 4(b) 修复）
    export_stamp = false,      -- 默认导出是否带时间戳（false = 覆盖同名文件；Ctrl+Shift+E 始终带戳）
    hide_export_json = true,   -- 把导出的同名 .json 设成隐藏（减少目录里的视觉重复）
    python = 'python',         -- 老版本 mpv 的输入框兜底解释器
    helper = '',               -- 自定义输入框脚本（留空用内置）
    bar_scale = 1.0,           -- 第 8 条：Pr 风格控制栏的额外缩放（1.0 = 只随窗口自适应）
    bar_tooltip = false,       -- 第 8 条：鼠标悬停时在按钮上方显示按钮名（默认关）
    tl = true,                 -- 第 9 条：Pr 风格下是否显示那条可缩放时间轴（默认开）
    tl_scale = 2.0,            -- 第 9 条：时间轴自己的缩放因子（Pr 里时间轴高度 ≈ 控制栏的 2~3 倍）
    tl_min_frames = 40,        -- 第 9 条：时间轴最小跨度（帧）——滚轮最多放大到这么多帧（r47：40 f ≈ Pr 实测 43 f）
    tl_min_mode = 'frames',    -- 第 9 条：最小跨度口径 frames = 只按帧（与片长无关，Pr 实测，默认）| px = 旧行为（用 tl_min_px 抬高，随片长线性放大）
    tl_min_px = 40,            -- 第 9 条：仅 tl_min_mode=px 时生效 —— 概览条两圆最小间距（像素）
    tl_zoom_steps = '1.003,1.001,1.01',  -- 第 9 条：滚轮缩放步长（普通,Ctrl细,Shift粗）——用户实测手感值
    tl_zoom_anchor = 'snap',   -- 第 9 条：缩放锚点 snap = 缩放后播放头落在区间正中（Pr NS1 实测定论，默认）| head = 死钉播放头 | center = 钉区间中心 | pr = 每档拉向中心
    tl_zoom_pull = 0.585,      -- 第 9 条：pr 的拉力 —— Pr 实测"每 ×2 一步把离中心的偏移乘 2/3"，即 pull = -log2(2/3)
    tl_key_step = 2.0,         -- 第 9 条：Alt+= / Alt+- 的步长（Pr 的 = 实测就是 ×2）
    tl_labels = true,          -- 第 9 条：刻度上是否显示时间戳（Pr 没有；默认开）
    tl_ov_map = 'bar',         -- 第 9 条：概览条映射 linear | sqrt | pow | bar（bar = Pr 实测形态，默认）
    tl_ov_pow = 'auto',        -- 第 9 条：仅 tl_ov_map=sqrt/pow 时生效（bar 模式的指数由 TL.bar_pow 现算，不读这里）
    tl_ov_k = 1.19,            -- 第 9 条：已弃用（bar 模式改成"中心线性 + 宽度幂律"后不再读它；留字段只为 ui.json 兼容）
    tl_ov_min_px = 0,          -- 第 9 条：概览条最小跨度 —— **两环中心距**（px）。0 = 自动 round(22 * display-hidpi-scale)。
                               --   22 是 Pr 实测的绝对逻辑像素常量：1280×800@100% 与 2560×1600@175%
                               --   折回逻辑后都是 22.0，即它不随窗口大小变、只按系统 dpi 放大。
                               --   **口径**：这里只是环心距；绘制时两端各再外扩一个环半径才是亮段总宽，
                               --   反解（bar_solve_px 的 wmin）归一到同一个数 —— 两处必须同源，否则拖到最窄会漂（P4）。
    tl_ov_pin = 'px',          -- 第 9 条：拖圆缩放的钉住口径 px = 另一端像素不动、该端时间微调（Pr 实测：左端漂 12~16 帧，默认）| time = 另一端时间不动
    tl_hit_px = 0,             -- 第 9 条：概览条两个圆的命中半径（px）。0 = 用**视觉**半径（圆半径 + 描边 2），
                               --   与看到的圆一样大；>0 时以它为准（老口径 13 是"放大 1.1 倍"，会抢走中间横条）
    tl_dbg = 'off',            -- 第 9 条：拖圆取证输出 off | log（mpv 日志）| file（~~/source-markers-dbg.log，每帧一行）
    tl_ov_edge = 'pin',        -- 第 9 条：概览条贴片头/片尾时的映射 pin = 那一端钉死在 0/1（默认，跨过贴边瞬间会跳 6~21 px）| pr = 连续口径（不跳，但贴边那端会漂几 px）
    tl_play_follow = 'pr',     -- 第 9 条：播放跟随 off | pr（播放中不动、暂停追平居中，默认）| page（播到区间尾翻页）| center（始终居中）
    tl_tc_mid_dx = 14,         -- P36 外观调参：中点播放头时间戳的 x 偏移（px，正 = 右移；0 = 居中公式原值）—— 2026-12-28 用户滑块定稿 14
    tl_tc_right_dx = 28,       -- P36 外观调参：右端时间码的 x 偏移（px，正 = 右移；0 = 贴右公式原值）—— 2026-12-28 用户滑块定稿 28
    tl_edge_tol = 6,           -- 第 9 条：抓着的环顶住轨道端点之后，鼠标还得沿外推方向再走这么多**像素**才放下（0 = 贴住后下一帧就放）
    tl_dbl_s = 0.30,           -- P37（2027-01-01 用户 m24307）：双击时间阈值（秒，第一击按下 → 第二击按下）。
                               --   Pr 实测边界 ≈0.475（它用系统 DoubleClickTime 500 ms）；典型双击间隔 ≈150 ms ⇒ 阈值取 2× 左右 = 0.30
    tl_dbl_px = 2,             -- P37：双击空间容差（px）。Pr 实测 ±1；这里放宽 1 px ⇒ ±2（旧值 ±14 太松，是「太灵敏」的来源）
altfix_off = false,           -- 调试：altfix_off=yes 时不安装 WndProc 子类化（对照实验用）
tl_grab_feel = 'mouse',    -- 第 9 条：拖圆缩放手感 mouse（抓哪端动哪端、另一端钉死，默认）| pr（两阶段：缩=远端动、放=被抓端动；跨度缩到 2×(播放头−近端) 以下会改成以播放头对称 ⇒ 钉住端漂移，用户上机否决）
}
opts.read_options(o, 'source-markers')

-- Pr 标记色（索引与名称/近似色值一一对应；色值仅用于 OSD 显示）
-- Pr 标记色 0..7（索引语义由契约 §4 冻结：绿红紫橙黄白蓝青）。
-- 色值优先从**共享表** portable_config/marker-colors.json 读取（1.2.0「交织」①），
-- 下面这份内置表是**回退**：共享表缺失/不完整时仍能正常工作。
-- 这份回退必须与共享表一致 —— tools/_sm-export-test.js 里有守卫会盯着。
local COLORS = {
    [0] = { name = '绿', rgb = { 0x71, 0x86, 0x37 } },
    [1] = { name = '红', rgb = { 0xD2, 0x2C, 0x36 } },
    [2] = { name = '紫', rgb = { 0xAF, 0x8B, 0xB1 } },
    [3] = { name = '橙', rgb = { 0xE9, 0x6F, 0x24 } },
    [4] = { name = '黄', rgb = { 0xD0, 0xA1, 0x2B } },
    [5] = { name = '白', rgb = { 0xFF, 0xFF, 0xFF } },
    [6] = { name = '蓝', rgb = { 0x42, 0x8D, 0xFC } },
    [7] = { name = '青', rgb = { 0x19, 0xF4, 0xD6 } },
}
local function ass_color(i)
    local c = COLORS[i] or COLORS[1]
    local r, g, b = c.rgb[1], c.rgb[2], c.rgb[3]
    return string.format('&H%02X%02X%02X&', b, g, r)
end
local function color_name(i)
    local c = COLORS[i]
    if not c then return '?' end
    return c.name
end

local S = {
    markers = {},       -- { t=秒, name=, comment=, color= }
    color = tonumber(o.default_color) or 0,
    show_list = false,
    overlay = nil,
    sidecar = nil,      -- 当前视频对应的 sidecar 路径
    last_export = nil,
}

local function trim(s)
    return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function log(fmt, ...)
    msg.info(string.format(fmt, ...))
end

local function notify(text, dur)
    mp.osd_message(text, dur or 2)          -- P39 补：可指定停留秒数（只读启动提示用更长的 5 s）
end

local function expand(path)
    return mp.command_native({ 'expand-path', path })
end

local function file_exists(path)
    if not path or path == '' then return false end
    local f = io.open(path, 'rb')
    if f then f:close() return true end
    return false
end

local function is_local_file(path)
    if not path or path == '' then return false end
    if path:match('^%a[%w+%.%-]*://') then return false end
    return true
end

local function dir_of(path)
    return path:match('^(.*)[/\\][^/\\]*$')
end

local function base_of(path)
    local name = path:match('([^/\\]+)$') or path
    return (name:gsub('%.[^%.]*$', ''))
end

local function read_file(path)
    local f = io.open(path, 'rb')
    if not f then return nil end
    local data = f:read('*a')
    f:close()
    if data and data:sub(1, 3) == '\239\187\191' then data = data:sub(4) end  -- 去 BOM
    return data
end

local function write_file_atomic(path, data)
    -- 「写 .tmp → 删原文件 → 改名」这三步在 Windows 上都可能被**瞬时占用**打断
    -- （杀软扫描刚写出的文件、别的进程短暂打开等），系统给的就是 EACCES / "Permission denied"。
    -- 真机上表现为"导出失败 + 视频旁 sidecar 同时写不进去"（两处都走这个函数），
    -- 历史记录见 docs\归档\改动说明-1.1.0「并轨」.md §6。所以这里做三件事：
    --   ① 最多 4 轮重试（失败时短暂等待，只等到真的失败才有开销）；
    --   ② 仍然不行就**退化为直接覆盖写目标**（牺牲原子性，先保证能用）；
    --   ③ 报错**点名是哪一步**失败（写临时文件 / 删原文件 / 改名 / 直接写），
    --      这样下次复发时光看 OSD 就知道卡在哪一步。
    local last = nil
    for attempt = 1, 4 do
        local tmp = path .. '.tmp'
        local f, oserr = io.open(tmp, 'wb')
        if not f then
            last = string.format('第①步写临时文件失败：%s（系统错误：%s）', tmp, tostring(oserr))
        else
            f:write(data)
            f:close()
            local removed, rerr = true, nil
            if file_exists(path) then
                local rok
                rok, rerr = os.remove(path)
                if not rok then removed = false; last = string.format('第②步删除原文件失败：%s（%s）', path, tostring(rerr)) end
            end
            if removed then
                local ok, err = os.rename(tmp, path)
                if ok then
                    if attempt > 1 then msg.verbose(string.format('写文件重试成功（第 %d 轮）：%s', attempt, path)) end
                    return true
                end
                last = string.format('第③步改名失败：%s → %s（%s）', tmp, path, tostring(err))
                os.remove(tmp)
            end
        end
        if attempt < 4 then
            local t0 = os.clock()
            while os.clock() - t0 < 0.12 do end      -- 只在失败路径上等一下（总开销 < 0.4s）
        end
    end
    local f2, oserr2 = io.open(path, 'wb')
    if f2 then
        f2:write(data)
        f2:close()
        msg.warn(string.format('原子写入失败，已退化为直接覆盖写：%s（%s）', path, tostring(last)))
        return true, '（已退化为直接写入）'
    end
    return false, string.format('%s ／ 直接覆盖写也失败：%s', tostring(last), tostring(oserr2))
end

----------------------------------------------------------------------
-- 帧率与时间码
----------------------------------------------------------------------

local function get_fps()
    local f = mp.get_property_number('container-fps')
    if not f or f <= 0 then f = mp.get_property_number('estimated-vf-fps') end
    if not f or f <= 0 then f = mp.get_property_number('video-params/fps') end
    if not f or f <= 0 then return nil end
    return f
end

-- 是否可变帧率（容器帧率与实测帧率明显不一致）
local function is_vfr()
    local a = mp.get_property_number('container-fps')
    local b = mp.get_property_number('estimated-vf-fps')
    if a and b and a > 0 and b > 0 and math.abs(a - b) > 0.05 then return true end
    return false
end

-- 时间码。必须与 Pr 侧 parseTimeToSeconds 严格互逆：
--   Pr 用  sec = HH*3600 + MM*60 + SS + FF / realFps
-- 所以这里按「整秒 + 真实帧率的帧号」拆，而不是把总帧数按四舍五入后的整数帧率取模
-- （后者在 29.97/23.976 上会线性漂移：300s 处偏 ~9 帧、600s 处偏 ~18 帧）。
-- 注意：不要改回「先算总帧数再拆位」——那是 Pr 侧 secondsToTimecode 的算法。
local function to_timecode(sec, fps)
    local f = tonumber(fps) or 25
    if f <= 0 then f = 25 end
    sec = tonumber(sec) or 0
    if sec < 0 then sec = 0 end                              -- 规范 §3：写入方禁止产出负数
    local maxff = math.ceil(f - 1e-9)                        -- 合法帧号上界（不含）；整数帧率时等于名义帧率
    if maxff < 1 then maxff = 1 end
    local whole = math.floor(sec)
    local ff = math.floor((sec - whole) * f + 0.5)
    if ff >= maxff then                                      -- 边界进位（如 25fps 的 3.999s）
        ff = 0
        whole = whole + 1
    end
    if ff < 0 then ff = 0 end
    return string.format('%02d:%02d:%02d:%02d',
        math.floor(whole / 3600), math.floor((whole % 3600) / 60), whole % 60, ff)
end

-- 帧率是否整数（29.97/23.976 这类非整数帧率下不建议写时间码）
local function fps_is_integer(fps)
    if not fps or fps <= 0 then return false end
    return math.abs(fps - math.floor(fps + 0.5)) < 0.001
end

local function to_hms_ms(sec)
    sec = math.max(0, tonumber(sec) or 0)
    local total = math.floor(sec * 1000 + 0.5)
    local ms = total % 1000
    local s = math.floor(total / 1000)
    return string.format('%02d:%02d:%02d.%03d',
        math.floor(s / 3600), math.floor((s % 3600) / 60), s % 60, ms)
end

-- 与 Pr 侧 parseTimeToSeconds 同规则：秒 / MM:SS / HH:MM:SS(.mmm) / HH:MM:SS:FF
local function parse_time(str, fps)
    str = trim(str)
    if str == '' then return nil end
    if str:match('^%-?%d+%.?%d*$') then return tonumber(str) end
    local p = {}
    for piece in str:gmatch('[^:]+') do p[#p + 1] = trim(piece) end
    local n = #p
    if n == 4 then
        local a, b, c, d = tonumber(p[1]), tonumber(p[2]), tonumber(p[3]), tonumber(p[4])
        if not (a and b and c and d) then return nil end
        return a * 3600 + b * 60 + c + d / (tonumber(fps) or 25)
    elseif n == 3 then
        local a, b, c = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
        if not (a and b and c) then return nil end
        return a * 3600 + b * 60 + c
    elseif n == 2 then
        local a, b = tonumber(p[1]), tonumber(p[2])
        if not (a and b) then return nil end
        return a * 60 + b
    end
    return nil
end

-- 导出用的时间字段
local function time_field(sec)
    local mode = o.time_format
    local fps = get_fps()
    if mode == 'ff' then return to_timecode(sec, fps or 25) end
    if mode == 'sec' then return string.format('%.3f', sec) end
    if mode == 'auto' then
        -- 只有「整数帧率且不是 VFR」才写时间码，否则写毫秒（毫秒与帧率无关，绝不会错位）
        if fps and fps_is_integer(fps) and not is_vfr() then return to_timecode(sec, fps) end
        return to_hms_ms(sec)
    end
    return to_hms_ms(sec)   -- 默认 ms
end

----------------------------------------------------------------------
-- JSON（优先用 mpv 自带；老版本用内置兜底实现）
----------------------------------------------------------------------

local function json_escape(s)
    s = tostring(s or '')
    s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
    s = s:gsub('[%z\1-\31]', function(c) return string.format('\\u%04x', string.byte(c)) end)
    return '"' .. s .. '"'
end

local function fallback_json_encode(v)
    local t = type(v)
    if v == nil then return 'null' end
    if t == 'boolean' then return v and 'true' or 'false' end
    if t == 'number' then
        if v ~= v or v == math.huge or v == -math.huge then return 'null' end
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format('%d', v) end
        return string.format('%.6f', v)
    end
    if t == 'string' then return json_escape(v) end
    if t == 'table' then
        local is_array = true
        local n = 0
        for k in pairs(v) do
            n = n + 1
            if type(k) ~= 'number' then is_array = false break end
        end
        if is_array and n == #v then
            local out = {}
            for i = 1, #v do out[i] = fallback_json_encode(v[i]) end
            return '[' .. table.concat(out, ',') .. ']'
        end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        local out = {}
        for _, k in ipairs(keys) do
            out[#out + 1] = json_escape(tostring(k)) .. ':' .. fallback_json_encode(v[k])
        end
        return '{' .. table.concat(out, ',') .. '}'
    end
    return 'null'
end

local function json_encode(v)
    if utils.format_json then
        local ok, res = pcall(utils.format_json, v)
        if ok and type(res) == 'string' then return res end
    end
    return fallback_json_encode(v)
end

local function utf8_encode(cp)
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
    end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 0x1000),
            0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end
    return string.char(0xF0 + math.floor(cp / 0x40000),
        0x80 + math.floor(cp / 0x1000) % 0x40,
        0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local function fallback_json_decode(text)
    local pos = 1
    local function skip()
        while true do
            local c = text:sub(pos, pos)
            if c == ' ' or c == '\t' or c == '\n' or c == '\r' then pos = pos + 1 else break end
        end
    end
    local parse_value
    local function parse_string()
        pos = pos + 1
        local out = {}
        while pos <= #text do
            local c = text:sub(pos, pos)
            if c == '"' then pos = pos + 1 return table.concat(out) end
            if c == '\\' then
                local e = text:sub(pos + 1, pos + 1)
                if e == 'n' then out[#out + 1] = '\n' pos = pos + 2
                elseif e == 't' then out[#out + 1] = '\t' pos = pos + 2
                elseif e == 'r' then out[#out + 1] = '\r' pos = pos + 2
                elseif e == 'b' then out[#out + 1] = '\b' pos = pos + 2
                elseif e == 'f' then out[#out + 1] = '\f' pos = pos + 2
                elseif e == 'u' then
                    local hex = text:sub(pos + 2, pos + 5)
                    local cp = tonumber(hex, 16) or 63
                    pos = pos + 6
                    if cp >= 0xD800 and cp <= 0xDBFF then
                        local hex2 = text:sub(pos, pos + 1)
                        if hex2 == '\\u' then
                            local lo = tonumber(text:sub(pos + 2, pos + 5), 16) or 0
                            if lo >= 0xDC00 and lo <= 0xDFFF then
                                cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                                pos = pos + 6
                            end
                        end
                    end
                    out[#out + 1] = utf8_encode(cp)
                else out[#out + 1] = e pos = pos + 2 end
            else
                out[#out + 1] = c
                pos = pos + 1
            end
        end
        error('字符串未闭合')
    end
    parse_value = function()
        skip()
        local c = text:sub(pos, pos)
        if c == '{' then
            pos = pos + 1
            local obj = {}
            skip()
            if text:sub(pos, pos) == '}' then pos = pos + 1 return obj end
            while true do
                skip()
                local key = parse_string()
                skip()
                if text:sub(pos, pos) ~= ':' then error('缺少冒号') end
                pos = pos + 1
                obj[key] = parse_value()
                skip()
                local d = text:sub(pos, pos)
                if d == ',' then pos = pos + 1
                elseif d == '}' then pos = pos + 1 break
                else error('对象语法错误') end
            end
            return obj
        elseif c == '[' then
            pos = pos + 1
            local arr = {}
            skip()
            if text:sub(pos, pos) == ']' then pos = pos + 1 return arr end
            while true do
                arr[#arr + 1] = parse_value()
                skip()
                local d = text:sub(pos, pos)
                if d == ',' then pos = pos + 1
                elseif d == ']' then pos = pos + 1 break
                else error('数组语法错误') end
            end
            return arr
        elseif c == '"' then
            return parse_string()
        elseif text:sub(pos, pos + 3) == 'true' then pos = pos + 4 return true
        elseif text:sub(pos, pos + 4) == 'false' then pos = pos + 5 return false
        elseif text:sub(pos, pos + 3) == 'null' then pos = pos + 4 return nil
        else
            local num = text:match('^%-?%d+%.?%d*[eE]?[%+%-]?%d*', pos)
            if not num or num == '' then error('无法解析的值 @' .. pos) end
            pos = pos + #num
            return tonumber(num)
        end
    end
    local ok, res = pcall(parse_value)
    if not ok then return nil, res end
    return res
end

local function json_decode(text)
    if utils.parse_json then
        local ok, res = pcall(utils.parse_json, text)
        if ok and res ~= nil then return res end
    end
    return fallback_json_decode(text)
end

----------------------------------------------------------------------
-- 标记文件解析（与 Pr 侧 extension/client/main.js 同规则）
----------------------------------------------------------------------

local KEY_TIME = '^(time|tc|timecode|start|in|timestamp|时间|时间码|时间戳|起始)$'
local KEY_NAME = '^(name|title|label|名称|标题|标签)$'
local KEY_DESC = '^(comment|comments|desc|description|content|text|note|notes|内容|备注|描述|正文|说明)$'
local KEY_COLOR = '^(color|colour|颜色)$'

local function detect_delimiter(head)
    if head:find('\t', 1, true) then return '\t' end
    local sc = select(2, head:gsub(';', ''))
    local cc = select(2, head:gsub(',', ''))
    if sc > cc then return ';' end
    return ','
end

local function parse_csv(text)
    local first = text:match('^[^\r\n]*') or ''
    local delim = detect_delimiter(first)
    local rows, row, cur, in_q, i = {}, {}, {}, false, 1
    local n = #text
    while i <= n do
        local c = text:sub(i, i)
        if in_q then
            if c == '"' then
                if text:sub(i + 1, i + 1) == '"' then cur[#cur + 1] = '"' i = i + 1
                else in_q = false end
            else cur[#cur + 1] = c end
        elseif c == '"' then in_q = true
        elseif c == delim then row[#row + 1] = table.concat(cur) cur = {}
        elseif c == '\n' then
            row[#row + 1] = table.concat(cur) cur = {}
            rows[#rows + 1] = row row = {}
        elseif c ~= '\r' then cur[#cur + 1] = c end
        i = i + 1
    end
    if #cur > 0 or #row > 0 then
        row[#row + 1] = table.concat(cur)
        rows[#rows + 1] = row
    end
    local out = {}
    for _, r in ipairs(rows) do
        local has = false
        for _, v in ipairs(r) do if trim(v) ~= '' then has = true break end end
        if has then out[#out + 1] = r end
    end
    return out
end

local function map_columns(header)
    local m = { time = 1, name = -1, desc = -1, color = -1 }
    for i, h in ipairs(header) do
        h = trim(h)
        if h:match(KEY_TIME) then m.time = i
        elseif h:match(KEY_NAME) then m.name = i
        elseif h:match(KEY_DESC) then m.desc = i
        elseif h:match(KEY_COLOR) then m.color = i end
    end
    return m
end

-- 颜色索引规范化：规范 §4 要求写入方只产出 0..7 的整数。
-- 注意 NaN：LuaJIT 的 tonumber('NaN') 得到 NaN，而 NaN 与任何数比较都为 false，
-- 所以必须用「肯定式」判断（n == n 且落在区间内），否则 nan 会一路写进 CSV/JSON。
local function normalize_color(v)
    if v == nil or trim(v) == '' then return 0 end          -- 缺列/空值：静默按 0
    local n = tonumber(v)
    if not n or n ~= n then                                  -- 非数字 / NaN
        msg.warn(string.format('颜色值 %q 不是数字，已按 0 处理', tostring(v)))
        return 0
    end
    n = math.floor(n)
    if not (n >= 0 and n <= 7) then
        msg.warn(string.format('颜色索引 %s 超出 0..7，已按 0 处理', tostring(v)))
        return 0
    end
    return n
end

-- 条目级跳过计数（规范 §6 读取方保证 1：跳过的条目必须告警，不能静默）
local skip_count = 0

local function rows_to_markers(rows, fps)
    if #rows == 0 then return {} end
    local header = rows[1]
    local looks_header = parse_time(header[1], fps) == nil
    local hit = false
    for _, h in ipairs(header) do
        h = trim(h)
        if h:match(KEY_TIME) or h:match(KEY_NAME) or h:match(KEY_DESC) then hit = true break end
    end
    local has_header = looks_header and hit
    local map = has_header and map_columns(header) or { time = 1, name = 2, desc = 3, color = 4 }
    local body = rows
    if has_header then
        body = {}
        for i = 2, #rows do body[#body + 1] = rows[i] end
    end
    local out = {}
    for _, r in ipairs(body) do
        local sec = parse_time(r[map.time], fps)
        if sec then
            out[#out + 1] = {
                t = sec,
                name = map.name > 0 and trim(r[map.name]) or '',
                comment = map.desc > 0 and trim(r[map.desc]) or '',
                color = normalize_color(map.color > 0 and trim(r[map.color]) or nil),
            }
        else
            skip_count = skip_count + 1
        end
    end
    return out
end

local function parse_srt(text)
    local out = {}
    local block = {}
    local function flush()
        if #block == 0 then return end
        local tline, tindex = nil, nil
        for i, line in ipairs(block) do
            if line:find('-->', 1, true) then tline, tindex = line, i break end
        end
        if tline then
            local start = trim(tline:match('^(.-)%-%->') or ''):gsub(',', '.')
            local p = {}
            for piece in start:gmatch('[^:]+') do p[#p + 1] = tonumber(trim(piece)) end
            if #p == 3 and p[1] and p[2] and p[3] then
                local lines = {}
                for i = tindex + 1, #block do
                    if trim(block[i]) ~= '' then lines[#lines + 1] = trim(block[i]) end
                end
                out[#out + 1] = {
                    t = p[1] * 3600 + p[2] * 60 + p[3],
                    name = '',
                    comment = table.concat(lines, ' '),
                    color = 0,
                }
            end
        end
        block = {}
    end
    for line in (text:gsub('\r\n', '\n') .. '\n\n'):gmatch('([^\n]*)\n') do
        if trim(line) == '' then flush() else block[#block + 1] = line end
    end
    return out
end

local function parse_json_markers(text, fps)
    local data = json_decode(text)
    if type(data) ~= 'table' then return {} end
    -- 规范 §6：读到形状不对的 JSON 只能「这一份没解析出东西」，绝不能让异常冲出去
    -- （mpv 对未捕获的脚本错误是直接销毁脚本客户端：键位注销、消息全失效）
    if type(data.markers) == 'table' then data = data.markers
    elseif type(data.data) == 'table' then data = data.data
    elseif data.markers ~= nil or data.data ~= nil then
        msg.warn('JSON 里的 markers/data 不是数组，已忽略')
        return {}
    end
    if type(data) ~= 'table' then return {} end
    -- 裸对象（非数组）也容忍：当作单条标记
    if data.time ~= nil or data.t ~= nil or data.tc ~= nil then data = { data } end
    local out = {}
    for _, item in ipairs(data) do
        if type(item) == 'table' then
            local t = item.time
            if t == nil then t = item.tc end
            if t == nil then t = item.start end
            if t == nil then t = item.startTime end      -- 与 Pr 面板的兼容链保持一致
            if t == nil then t = item.t end
            local sec = parse_time(t, fps)
            if sec then
                out[#out + 1] = {
                    t = sec,
                    name = trim(item.name or item.title or item.label or ''),
                    comment = trim(item.comment or item.comments or item.desc or item.description
                        or item.text or item.note or ''),
                    color = normalize_color(item.color or item.colour),
                }
            else
                skip_count = skip_count + 1
            end
        else
            skip_count = skip_count + 1
        end
    end
    return out
end

-- 统一入口：JSON / SRT / CSV(TSV)。
-- 最外层再包一层 pcall：任何解析异常都退化成「0 条标记 + 告警」，不影响插件继续工作。
-- 返回 markers, skipped（skipped = 被跳过的坏条目数）
local function parse_marker_file(text, fps)
    skip_count = 0
    local ok, result = pcall(function()
        text = trim(text)
        if text == '' then return {} end
        local first = text:sub(1, 1)
        if first == '[' or first == '{' then
            return parse_json_markers(text, fps)
        end
        if text:match('^%d+%s*\r?\n%s*%d%d?:%d%d:%d%d[,%.]%d+%s*%-%->') then
            return parse_srt(text)
        end
        return rows_to_markers(parse_csv(text), fps)
    end)
    if not ok then
        msg.warn('标记文件解析失败，已忽略：' .. tostring(result))
        return {}, skip_count
    end
    return result or {}, skip_count
end

----------------------------------------------------------------------
-- 状态存取
----------------------------------------------------------------------

-- ①共享颜色表：读 portable_config/marker-colors.json 覆盖内置表。
-- 只在**整表完整**（8 条、索引 0..7、hex 合法）时才采用，否则保留内置回退 ——
-- 宁可用旧色，也不能因为一个坏文件让插件半死不活。
local COLOR_TABLE_STATE = '内置回退表'
local function hex_to_rgb(h)
    if type(h) ~= 'string' then return nil end
    h = h:gsub('^#', '')
    if #h ~= 6 or h:match('^%x%x%x%x%x%x$') == nil then return nil end
    return { tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16) }
end
local function apply_shared_colors()
    local path = expand('~~home/marker-colors.json')
    if not path or not file_exists(path) then
        COLOR_TABLE_STATE = '内置回退表（共享表不存在）'
        return
    end
    local text = read_file(path)
    if not text then COLOR_TABLE_STATE = '内置回退表（共享表读不出）' return end
    local ok, d = pcall(json_decode, text)
    if not ok or type(d) ~= 'table' or type(d.colors) ~= 'table' then
        COLOR_TABLE_STATE = '内置回退表（共享表解析失败）'
        return
    end
    local fresh = {}
    for _, c in ipairs(d.colors) do
        local i = tonumber(c.index)
        local rgb = hex_to_rgb(c.hex)
        if not i or i < 0 or i > 7 or type(c.name) ~= 'string' or c.name == '' or not rgb then
            COLOR_TABLE_STATE = '内置回退表（共享表有条目不合法）'
            return
        end
        fresh[i] = { name = c.name, rgb = rgb }
    end
    for i = 0, 7 do
        if not fresh[i] then COLOR_TABLE_STATE = '内置回退表（共享表缺索引 ' .. i .. '）' return end
    end
    COLORS = fresh
    COLOR_TABLE_STATE = '共享表 ' .. path
end

local function sort_markers()
    table.sort(S.markers, function(a, b) return a.t < b.t end)
end

local function ensure_dir(dir)
    if not dir or dir == '' then return end
    local info = utils.file_info and utils.file_info(dir) or nil
    if info and info.is_dir then return end
    local ok, _, code = os.execute('mkdir "' .. dir:gsub('/', '\\') .. '" 2>nul')
    -- Lua 5.1 返回数字（0 = 成功），5.2+ 返回 true/nil
    local failed = (ok == false) or (type(ok) == 'number' and ok ~= 0)
    if failed and code ~= nil then
        msg.warn(string.format('建目录可能失败（code=%s）：%s', tostring(code), dir))
    end
end

-- 绝对路径判定：mpv 的 expand-path 在 config-dir 不可用时会把 ~~home/xxx 变成相对路径，
-- 那样插件就会在「进程当前目录」里造目录（--no-config 场景实测过）。
local function is_absolute(path)
    if not path or path == '' then return false end
    if path:match('^%a:[/\\]') then return true end        -- C:\ 或 C:/
    if path:match('^[/\\][/\\]') then return true end       -- UNC \\server\share
    if path:match('^/') then return true end                -- POSIX
    return false
end

-- 目录候选：展开后必须是绝对路径，否则依次退回 TEMP / 当前目录
local function resolve_dir(spec)
    local cand = {}
    if spec and spec ~= '' then cand[#cand + 1] = expand(spec) end
    cand[#cand + 1] = expand('~~home/markers')
    local tmp = os.getenv('TEMP') or os.getenv('TMP')
    if tmp and tmp ~= '' then cand[#cand + 1] = tmp .. '\\source-markers' end
    for _, c in ipairs(cand) do
        if is_absolute(c) then return c end
    end
    return nil
end

-- Windows 文件名净化（流输入的 filename 可能含 : 等非法字符，也可能是 CON/NUL 这类保留设备名）
local RESERVED = {
    CON = true, PRN = true, AUX = true, NUL = true,
    COM1 = true, COM2 = true, COM3 = true, COM4 = true, COM5 = true,
    COM6 = true, COM7 = true, COM8 = true, COM9 = true,
    LPT1 = true, LPT2 = true, LPT3 = true, LPT4 = true, LPT5 = true,
    LPT6 = true, LPT7 = true, LPT8 = true, LPT9 = true,
}
local function safe_filename(name)
    name = tostring(name or 'stream')
    name = name:gsub('[\\/:*?"<>|]', '_')
    name = name:gsub('^%s+', ''):gsub('%s+$', '')
    name = name:gsub('%.+$', '')                      -- Windows 不允许以点结尾
    if name == '' then name = 'stream' end
    local stem = name:match('^([^%.]+)') or name
    if RESERVED[stem:upper()] then name = name .. '_' end
    if #name > 120 then name = name:sub(1, 120) end    -- 给目录与后缀留余量
    return name
end

-- 统一的标记文档结构（规范 v1 §2）：键名与 Pr 面板认的 JSON 一致，
-- 因此导出文件与 sidecar 都可以直接拿去 Pr 里导入。
-- ── 出入点（第 7 条）状态与读数 ────────────────────────────────────────
-- 一律用【帧号】存：r31 的教训是"毫秒值落在帧间会造成差一帧"，出入点必须帧对齐。
-- ⚠ 这三样必须定义在 export_doc **之前**：Lua 的 local 只在其声明之后可见，
--   放到文件后段会让 export_doc 里的引用变成全局 nil（r16 那次前向引用同款坑）。
local IN_FRAME, OUT_FRAME = nil, nil
local function frame_seconds(f)
    local fps = get_fps() or 25
    return f / fps
end
local function inout_summary()
    if not IN_FRAME and not OUT_FRAME then return '未设出入点' end
    local fps = get_fps() or 25
    local a = IN_FRAME and to_timecode(frame_seconds(IN_FRAME), fps) or '—'
    local b = OUT_FRAME and to_timecode(frame_seconds(OUT_FRAME), fps) or '—'
    local extra = ''
    if IN_FRAME and OUT_FRAME and OUT_FRAME > IN_FRAME then
        extra = string.format('（%d 帧 / %.2fs）', OUT_FRAME - IN_FRAME, (OUT_FRAME - IN_FRAME) / fps)
    end
    return string.format('入 %s → 出 %s%s', a, b, extra)
end

local function export_doc()
    local fps = get_fps()
    local markers = {}
    for _, m in ipairs(S.markers) do
        -- name 列保留但恒为空：Pr 面板只认 comment 列，name 列一律忽略。
        -- 这里刻意不沿用 m.name —— 旧 sidecar / 外部文件里带进来的 M01 不会再被写回去。
        markers[#markers + 1] = {
            time = tonumber(string.format('%.3f', m.t)),
            tc = to_timecode(m.t, fps or 25),
            name = '',
            comment = m.comment or '',
            color = normalize_color(m.color),
        }
    end
    local doc = {
        format = 'source-markers',
        version = 1,
        created = os.date('!%Y-%m-%dT%H:%M:%SZ'),
        source = {
            file = mp.get_property('path') or '',
            fps = fps,
            durationSec = mp.get_property_number('duration'),
            timeFormat = o.time_format,
        },
        markers = markers,
    }
    -- 第 7 条：出入点写成【可选顶层字段 inout】（契约 §7：新增可选字段 = 仍是 v1；
    -- 契约要求读取方忽略未知字段 ⇒ 老读取方不受影响）。
    -- 只在设过至少一个端点时才写；未设的端点直接省略（Lua 的 nil 不入表）——
    -- 读取方对"字段缺失 / 端点缺失 / 端点为 null"都应视为未设。
    if IN_FRAME or OUT_FRAME then
        local io_doc = {}
        if IN_FRAME then io_doc['in'] = tonumber(string.format('%.3f', frame_seconds(IN_FRAME))) end
        if OUT_FRAME then io_doc.out = tonumber(string.format('%.3f', frame_seconds(OUT_FRAME))) end
        doc.inout = io_doc
    end
    return doc
end

-- 把文件设为隐藏（Windows）：防止新手误删/误改自动保存的 sidecar。
-- 非 Windows 或 attrib 不可用时静默跳过；os.execute 的返回值在 Lua 5.1/5.2 里不一致，
-- 所以这里只在真的看到失败码时记一条 debug 日志。
local function hide_file(path)
    if not o.hide_sidecar or not path or path == '' then return end
    if package.config:sub(1, 1) ~= '\\' then return end      -- 仅 Windows
    local ok = os.execute('attrib +h "' .. path .. '" 2>nul')
    if ok == false then msg.warn('设置隐藏属性失败: ' .. tostring(path)) end
end

local function sidecar_path()
    S.sidecar = nil
    local path = mp.get_property('path')
    if is_local_file(path) then
        local dir = dir_of(path) or '.'
        S.sidecar = dir .. '\\' .. base_of(path) .. '.mpv-autosave.json'
        return S.sidecar
    end
    if path and path ~= '' then
        local dir = resolve_dir(o.dir)
        if not dir then
            msg.warn('找不到可写的 sidecar 目录，已跳过 sidecar')
            return nil
        end
        S.sidecar = dir .. '\\' .. safe_filename(base_of(mp.get_property('filename') or 'stream')) .. '.mpv-autosave.json'
        return S.sidecar
    end
    return nil
end

local function save_sidecar()
    if not o.sidecar then return end
    local path = sidecar_path()
    if not path then return end
    ensure_dir(dir_of(path))
    local ok, err = write_file_atomic(path, json_encode(export_doc()))
    if not ok then
        msg.warn('sidecar 保存失败: ' .. tostring(err))
    else
        hide_file(path)      -- 设成隐藏，防新手误删/误改
    end
end

-- 面板/mpv 导出出来的标记文件（<素材名>_markers.json）。
-- 只认 sidecar 的话，Pr 面板导出之后 mpv 打开同一个素材是看不到的（用户实测反馈）。
local function exported_json_path()
    local p = mp.get_property('path')
    if not is_local_file(p) then return nil end
    return (dir_of(p) or '.') .. '\\' .. base_of(p) .. '_markers.json'
end
local function file_mtime(path)
    local info = utils.file_info and utils.file_info(path) or nil
    return info and info.mtime or nil
end

-- 选要载入的那个文件：sidecar 优先；若导出的标记文件存在且【比 sidecar 新】，则以它为准
-- （谁后写谁算数 —— 这样"Pr 导出 → mpv 打开"就能看到 Pr 的版本）。
-- 旧版 sidecar 名字（按使用顺序：r10 的方括号名 → 更早的 .marks.json）。
-- 只用来兜底读一次：读到了就照常用，下次保存会写到新名字下（用户不会因为改名丢标记）。
local LEGACY_SIDECAR_SUFFIXES = { '.marks[mpv-autosave].json', '.marks.json' }
local function legacy_sidecar_path()
    local p = mp.get_property('path')
    if not is_local_file(p) then return nil end
    local stem = (dir_of(p) or '.') .. '\\' .. base_of(p)
    for _, suf in ipairs(LEGACY_SIDECAR_SUFFIXES) do
        if file_exists(stem .. suf) then return stem .. suf end
    end
    return nil
end

local function pick_marker_file()
    local side, exp = sidecar_path(), exported_json_path()
    local has_side = side and file_exists(side)
    local has_exp = exp and file_exists(exp)
    if has_side and has_exp then
        local ms, me = file_mtime(side), file_mtime(exp)
        if ms and me and me > ms then return exp, 'export' end
        return side, 'sidecar'
    end
    if has_side then return side, 'sidecar' end
    if has_exp then return exp, 'export' end
    local leg = legacy_sidecar_path()
    if leg and file_exists(leg) then return leg, 'legacy' end
    return nil, nil
end

local function load_sidecar()
    S.markers = {}
    -- show_list 不在这里重置：它由界面状态文件持久化（见 load_ui_state），
    -- 否则每次换素材都会把「显示列表」的选择抹掉。
    update_overlay()
    if not o.sidecar then return end          -- sidecar=no 时既不写也不读
    local path, tag = pick_marker_file()
    if path then
        local text = read_file(path)
        local markers, skipped = {}, 0
        if text then markers, skipped = parse_marker_file(text, get_fps()) end
        S.markers = markers
        sort_markers()
        if skipped > 0 then
            msg.warn(string.format('标记文件里有 %d 条无法解析的标记，已跳过', skipped))
            notify(string.format('跳过 %d 条坏标记', skipped))
        end
        local tag_text = (tag == 'export') and '（来自导出文件）'
            or ((tag == 'legacy') and '（旧版 sidecar，之后会写到新名字）' or '')
        log('已载入 %d 个标记：%s%s', #S.markers, path, tag_text)
        if tag ~= 'sidecar' then
            -- 来源不是新名 sidecar（旧名 sidecar 或导出文件）→ 顺手把当前内容落到新名。
            -- 这样下次打开就直接用新名；旧文件/导出文件都原样留着，不删。
            save_sidecar()
            log('已把当前标记落到新名字：%s（来源：%s）', sidecar_path() or '?', path)
        end
        if #S.markers > 0 then
            notify(string.format('已载入 %d 个标记', #S.markers))
        end
    end
    update_overlay()
end

----------------------------------------------------------------------
-- OSD 覆盖层（标记列表）
----------------------------------------------------------------------

local function ass_escape(s)
    s = tostring(s or '')
    s = s:gsub('\\', '\\\\'):gsub('{', '\\{'):gsub('}', '\\}')
    s = s:gsub('[\r\n]+', ' ')
    return s
end

function update_overlay()
    if not o.overlay then return end
    if not S.overlay then
        if mp.create_osd_overlay then
            S.overlay = mp.create_osd_overlay('ass-events')
        else
            S.overlay = {
                data = '', res_x = 0, res_y = 0,
                update = function(self) mp.set_osd_ass(self.res_x, self.res_y, self.data) end,
                remove = function() mp.set_osd_ass(0, 0, '') end,
            }
        end
    end
    if not S.show_list or #S.markers == 0 then
        S.overlay.data = ''
        S.overlay:update()
        return
    end

    -- 坐标系：ass-events 的 res_x/res_y 就是 PlayRes，取当前 OSD 尺寸才能让 \pos 落在可见区域内
    local w, h = 0, 0
    if mp.get_osd_size then
        local ow, oh = mp.get_osd_size()
        w, h = tonumber(ow) or 0, tonumber(oh) or 0
    end
    if w <= 0 then w = 1280 end
    if h <= 0 then h = 720 end
    S.overlay.res_x = w
    S.overlay.res_y = h

    local size = tonumber(o.overlay_size) or 22
    local x = tonumber(o.overlay_x) or 40
    local y0 = tonumber(o.overlay_y) or 50
    local line_h = math.floor(size * 1.35)
    local fps = get_fps() or 25
    local limit = math.min(#S.markers, math.max(1, tonumber(o.overlay_limit) or 18))
    -- 小窗口时自动缩小行距，尽量都塞得下
    if y0 + limit * line_h > h then
        local avail = math.max(1, h - y0 - line_h)
        line_h = math.max(math.floor(size * 0.9), math.floor(avail / limit))
    end

    local head = mp.get_property_number('time-pos') or 0
    local lines = {}
    for i = 1, limit do
        local m = S.markers[i]
        local desc = m.comment
        -- 播放头正落在某个标记附近时给它加个标记符号
        local flag = (math.abs(m.t - head) <= (1 / fps) * 0.51) and '  <' or ''
        lines[#lines + 1] = string.format(
            '{\\an7\\pos(%d,%d)\\fs%d\\bord2\\shad0\\1c%s}%d  %s  %s%s',
            x, y0 + (i - 1) * line_h, size, ass_color(m.color),
            i, to_timecode(m.t, fps), ass_escape(desc), flag)
    end
    if #S.markers > limit then
        lines[#lines + 1] = string.format('{\\an7\\pos(%d,%d)\\fs%d\\1c&HFFFFFF&}... 共 %d 个标记（Ctrl+e 导出）',
            x, y0 + limit * line_h, size, #S.markers)
    end
    -- ass-events：每行会被当成一个 Dialogue 事件的 Text，不能带 [Script Info]/[Events] 头
    S.overlay.data = table.concat(lines, '\n')
    S.overlay:update()
end

-- 前向声明：下面这两件事定义在文件后段（Lua 的 local 必须先声明后使用）
local save_ui_state = nil        -- 界面状态持久化（定义在文件末尾附近）
local redraw_ui      = nil        -- 面板 / 帮助浮窗重绘（定义在按钮面板那一段之后）
UNDO                 = nil        -- P40：撤销栈（全局名；主 chunk 的 local 名额已满 200）
-- P5-1：输入框打开期间临时隐藏控制栏与时间轴。mpv 的 mp.input 输入框画在屏幕底部，
-- 正好被 Pr 风格控制栏压住（用户报「下方的操作栏会把 console 挡住」）。
-- 只在这个开关上做判断，不动 UI.bar —— 用户对 OSD 的设置不能因为我们弹一次输入框就被改掉。
local UI_INPUT_HIDDEN = false

-- P45（2027-01-02）：输入框/列表打开期间，连同 mpv 自带 OSC 一起藏掉（只有面板样式下 osc=yes）。
-- 实测：osc-visibility 属性不存在；osc=no/yes 切换是即时（同毫秒）卸载/重载 @osc.lua，开销可忽略。
INPUT_OSC_SAVED = nil
function input_osc_hide()
    if INPUT_OSC_SAVED == nil then
        local v = mp.get_property('osc')
        INPUT_OSC_SAVED = v or 'no'
        if v == 'yes' then mp.set_property('osc', 'no') end
    end
end
function input_osc_restore()
    if INPUT_OSC_SAVED == nil then return end
    local v = INPUT_OSC_SAVED
    INPUT_OSC_SAVED = nil
    if mp.get_property('osc') ~= v then mp.set_property('osc', v) end
end

local function toggle_list()
    S.show_list = not S.show_list
    update_overlay()
    if save_ui_state then save_ui_state() end
    notify(S.show_list and (string.format('标记列表：%d 条', #S.markers)) or '已隐藏标记列表')
end

----------------------------------------------------------------------
-- 标记操作
----------------------------------------------------------------------

local function head_time()
    return mp.get_property_number('time-pos')
end

-- 找离播放头最近的标记，但【只认 window 秒以内的】。
-- 4(b) 修复：原先不限定范围 → 会一路搜到全局最近的标记，把很远的标记删掉/改掉（用户实测踩到）。
-- 默认 1 秒（可用 script-opts=source-markers-nearest_window=秒 改）。
local NEAREST_WINDOW = tonumber(o.nearest_window) or 1.0
local function nearest_index(window)
    local head = head_time()
    if not head or #S.markers == 0 then return nil end
    window = window or NEAREST_WINDOW
    local idx, best = nil, nil
    for i, m in ipairs(S.markers) do
        local d = math.abs(m.t - head)
        if d <= window and (not best or d < best) then idx, best = i, d end
    end
    return idx
end

-- 同一帧不重复打标记：Pr 一个帧位只有一条标记。
-- 用"帧号"而不是秒来比较，避免浮点误差；帧号取离它最近的整帧。
local function frame_of(t, fps)
    if not t then return nil end
    fps = fps or get_fps() or 25
    if fps <= 0 then return nil end
    return math.floor(t * fps + 0.5)
end


local function set_in_point()
    local t = head_time()
    if not t then notify('没有正在播放的文件') return end
    if UNDO then UNDO.push('设入点') end
    IN_FRAME = frame_of(t)
    local cleared = ''
    if OUT_FRAME and OUT_FRAME <= IN_FRAME then OUT_FRAME = nil; cleared = '（原出点已清）' end
    notify('设入点：' .. inout_summary() .. cleared)
    log('设置入点：帧 %d t=%.3f%s', IN_FRAME, frame_seconds(IN_FRAME), cleared)
    -- 出入点变了必须**立刻重绘**：暂停时 time-pos 不再变化，否则控制栏的"转到入/出点"
    -- 要等到下一次播放（按 Space）才会由 time-pos 兜底重绘（用户实测反馈）
    if redraw_ui then redraw_ui() end
end
local function set_out_point()
    local t = head_time()
    if not t then notify('没有正在播放的文件') return end
    if UNDO then UNDO.push('设出点') end
    OUT_FRAME = frame_of(t)
    local cleared = ''
    if IN_FRAME and OUT_FRAME <= IN_FRAME then IN_FRAME = nil; cleared = '（原入点已清）' end
    notify('设出点：' .. inout_summary() .. cleared)
    log('设置出点：帧 %d t=%.3f%s', OUT_FRAME, frame_seconds(OUT_FRAME), cleared)
    if redraw_ui then redraw_ui() end
end
-- 区间武装：Enter 从入点播放时置位；到出点自动解除（解除后 Space 可自由续播）。
-- 「区间不消失」= 出入点本身一直保留；武装只是一个一次性的播放约束。
local RANGE_ARMED = false

local function clear_inout()
    if (IN_FRAME or OUT_FRAME) and UNDO then UNDO.push('清除出入点') end
    IN_FRAME, OUT_FRAME = nil, nil
    notify('已清除出入点')
    log('已清除出入点')
    if redraw_ui then redraw_ui() end
end

local function marker_at_same_frame(t)
    local f = frame_of(t)
    if f == nil then return nil end
    for i, m in ipairs(S.markers) do
        if frame_of(m.t) == f then return i end
    end
    return nil
end

-- 用户输入一律作为「正文」写进 comment 列，name 列留空。
-- Pr 面板的标记名只取「备注/comment 列」、name 列整列忽略，所以这里不生成任何占位名。
local function add_marker(comment)
    local t = head_time()
    if not t then
        notify('没有正在播放的文件')
        return
    end
    local dup = marker_at_same_frame(t)
    if dup then
        local text = comment and trim(comment) or ''
        if text ~= '' then
            if UNDO then UNDO.push('改正文') end
            S.markers[dup].comment = text
            save_sidecar()
            if S.show_list then update_overlay() end
            notify(string.format('此处已有标记，已更新正文：%s', text))
            log('同帧更新正文: t=%.3f comment=%s', S.markers[dup].t, text)
            if redraw_ui then redraw_ui() end      -- 暂停时 time-pos 不动 ⇒ 必须立刻重绘，不然时间轴不刷新
        else
            notify(string.format('此处已有标记（%s，同一帧不重复打）',
                to_timecode(S.markers[dup].t, get_fps() or 25)))
            log('同帧重复被忽略: t=%.3f', t)
        end
        return
    end
    local m = {
        t = t,
        name = '',                                -- name 列留空（Pr 只认 comment 列）
        comment = comment and trim(comment) or '',
        color = tonumber(S.color) or 0,
    }
    if UNDO then UNDO.push('打标记') end
    S.markers[#S.markers + 1] = m
    sort_markers()
    save_sidecar()
    if S.show_list then update_overlay() end
    notify(string.format('标记 %s  %s  %s', to_timecode(m.t, get_fps() or 25),
        color_name(m.color), m.comment))
    log('已加标记: t=%.3f color=%d name=%s comment=%s', m.t, m.color, m.name, m.comment)
    -- 用户 2027-01-01 报：暂停时打标记，时间轴上不出现新盾形（要动播放头/播放才刷）
    -- ⇒ 原来这里没重绘，只靠 time-pos 观察者（暂停时不触发）。补 redraw_ui（内部含 render_timeline）
    if redraw_ui then redraw_ui() end
end

local function set_color(idx)
    idx = tonumber(idx)
    if not idx or not COLORS[idx] then
        notify('颜色索引必须是 0..7')
        return
    end
    S.color = idx
    if redraw_ui then redraw_ui() end          -- 立刻重绘面板/帮助，不必等鼠标移出面板
    notify(string.format('当前颜色：%d %s', idx, color_name(idx)))
end

-- 「跳不动」的根因（真机取证，见改动说明）：
--   面板导出的标记时间是毫秒值，常常落在两帧之间（例：1.mp4 的 0.633 秒，30.000473fps，
--   0.633×30.000473 = 18.99 帧）。帧精确 seek 会落到"第一个 pts >= 目标"的帧 ⇒ 落在【后一帧】
--   ⇒ 播放头比标记晚一帧 ⇒ 反方向的 step_marker 会把同一个标记再选中一次，表现为"那个方向跳不动"。
-- 所以跳转前先把目标回退半帧：这样"第一个 pts >= 目标-半帧"必定就是标记所在的那一帧。
local function seek_to(t)
    local fps = get_fps()
    if fps and fps > 0 and t then
        -- P39 修（用户 2027-01-01 报 Alt+N 卡在第 20 条）：原来先减半帧再 seek，意图是抵消
        -- 「精确 seek 落到 pts ≥ 目标 的下一帧」。但 marker 的毫秒时间经 frame_of 四舍五入后常比
        -- 它那一帧的帧头晚不到半帧（如 60 fps 下 1462.792 → 帧 87768，帧头 1462.800）：减半帧后
        -- 目标 1462.784 落在**前一帧**里 → 播放头停在前一帧 → 「下一条」又算回同一条 → 死循环。
        -- 实测（2027-01-01，5GB OBS 素材 60 fps）：mpv 的 absolute+exact 落在「第一个 pts ≥ 目标」的帧 ⇒
        -- 目标取帧中点 (fr+0.5)/fps 反而会落到**下一帧**（如 #23 落成 95225 而非 95224，于是 prev 又算回 #23）。
        -- 正确取法：目标 = 该帧帧头略靠前一点点 (fr − 0.02)/fps ⇒ 第一个 pts ≥ 目标 的帧正是 fr。
        local fr = frame_of(t, fps)
        if fr then t = (fr - 0.02) / fps end
    end
    if o.hr_seek then
        -- 尊重用户的 mpv.conf：用户显式写了 hr-seek=no 就不要覆盖
        if mp.get_property('hr-seek') ~= 'no' then mp.set_property('hr-seek', 'yes') end
        mp.commandv('seek', tostring(t), 'absolute+exact')
    else
        -- 显式要求关键帧跳：mpv 的 absolute 默认就是精确的，必须加 keyframes 才退化
        mp.commandv('seek', tostring(t), 'absolute+keyframes')
    end
end

local function goto_marker(idx)
    idx = tonumber(idx)
    if not idx or not S.markers[idx] then
        notify('没有这个序号的标记')
        return
    end
    seek_to(S.markers[idx].t)
    notify(string.format('跳到 %d/%d  %s', idx, #S.markers, to_timecode(S.markers[idx].t, get_fps() or 25)))
    -- 同一件事也写进日志：跳转类问题的排查必须能看出"目标序号有没有前进"
    --（只发 notify 的话，日志里只剩"按键被路由了"，等于没证据 —— 本会话为此多绕了两轮）。
    log('跳到 %d/%d：t=%.3f（跳前播放头=%.3f）', idx, #S.markers, S.markers[idx].t, head_time() or -1)
end

local function step_marker(delta)
    if #S.markers == 0 then
        -- 跳标记时一条都没有：原来复用「附近 N 秒内没有标记」那句话，读起来像"标记在别处"，
        -- 实际是根本没有。跳转方向由 delta 决定，提示里也点一句，免得用户以为跳错方向。
        notify(string.format('该方向已没有标记（当前共 %d 条，按 M 新建）', #S.markers))
        return
    end
    local head = head_time() or 0
    -- 用【帧号】而不是秒来比较：跳转落点与标记时间本身就差着不到一帧（面板导出的毫秒值
    -- 多半落在帧间），用秒比会把"同一条标记"判成"还在前面/后面" ⇒ 那个方向永远跳不动。
    local hf = frame_of(head)
    local target = nil
    if delta > 0 then
        for i, m in ipairs(S.markers) do
            if not hf or (frame_of(m.t) or -1) > hf then target = i break end
        end
        if not target then
            -- P39 修：旧代码在这里 target = #S.markers（= 跳回最后一条自己）⇒ 到了末条后每按一次都「跳到 N/N」
            -- 看起来像卡死。改为明确提示没有下一条，不动。
            notify(string.format('已是最后一个标记（%d/%d）', #S.markers, #S.markers))
            log('next 计算：播放头=%.3f（帧 %s）→ 后面没有标记了（共 %d 条）', head, tostring(hf), #S.markers)
            return
        end
        log('next 计算：播放头=%.3f（帧 %s）→ 目标序号=%d（共 %d 条）', head, tostring(hf), target, #S.markers)
    else
        for i = #S.markers, 1, -1 do
            if not hf or (frame_of(S.markers[i].t) or -1) < hf then target = i break end
        end
        if not target then
            notify(string.format('已是第一个标记（1/%d）', #S.markers))
            log('prev 计算：播放头=%.3f（帧 %s）→ 前面没有标记了（共 %d 条）', head, tostring(hf), #S.markers)
            return
        end
        log('prev 计算：播放头=%.3f（帧 %s）→ 目标序号=%d（共 %d 条）', head, tostring(hf), target, #S.markers)
    end
    goto_marker(target)
end

-- ── 第 7 条 步骤 3：区间播放（向 Pr 源监视器看齐）──────────────────────
--   Enter  → 播放头吸到入点并开始播，同时【武装】区间
--   到出点 → 自动暂停（再补一次精确 seek 保证停在出点上）+ 自动解除武装
--   解除后 → Space 正常续播且不再被区间拦住；出入点保留，再按 Enter 重新武装
-- 这里单开一个 time-pos 观察者（mpv 允许同属性多个观察者），不动原来那个兜底重绘。
local function range_tick()
    if not RANGE_ARMED then return end
    if not IN_FRAME or not OUT_FRAME then return end
    local fps = get_fps() or 25
    local outsec = frame_seconds(OUT_FRAME)
    local t = head_time()
    if not t or t < outsec then return end
    mp.set_property('pause', 'yes')
    seek_to(outsec)
    RANGE_ARMED = false
    notify('已到出点，暂停（区间保留：Space 继续 / Enter 重新开始）')
    log('到达出点，已暂停：t=%.3f 出点=%.3f（区间已解除）', t, outsec)
    if render_mode_badge then render_mode_badge() end
end
mp.observe_property('time-pos', 'number', function() range_tick() end)

local function play_from_in()
    if not IN_FRAME then
        notify('还没有入点：I 设入点 / O 设出点')
        log('从入点播放：还没有入点')
        return
    end
    local fps = get_fps() or 25
    local insec = frame_seconds(IN_FRAME)
    seek_to(insec)
    mp.set_property('pause', 'no')
    RANGE_ARMED = true
    local tail = OUT_FRAME and (' → ' .. to_timecode(frame_seconds(OUT_FRAME), fps))
                          or '（未设出点，不受限）'
    notify('从入点播放 ' .. to_timecode(insec, fps) .. tail)
    log('从入点播放：入点帧 %d t=%.3f ｜ 出点%s', IN_FRAME, insec,
        OUT_FRAME and ('帧 ' .. OUT_FRAME .. string.format(' t=%.3f', frame_seconds(OUT_FRAME))) or '未设（不受限）')
    if render_mode_badge then render_mode_badge() end
end

local function delete_nearest()
    local idx = nearest_index()
    if not idx then
        notify(string.format('附近 %g 秒内没有标记（当前共 %d 条）', NEAREST_WINDOW, #S.markers))
        return
    end
    if UNDO then UNDO.push('删除标记') end
    local m = table.remove(S.markers, idx)
    save_sidecar()
    update_overlay()
    notify(string.format('已删除 %s', to_timecode(m.t, get_fps() or 25)))
    log('已删除标记: t=%.3f', m.t)
    if redraw_ui then redraw_ui() end              -- 同上：暂停时也要立刻刷新时间轴
end

local function clear_markers()
    local n = #S.markers
    if n > 0 and UNDO then UNDO.push('清空标记') end
    S.markers = {}
    save_sidecar()
    update_overlay()
    notify(string.format('已清空 %d 个标记', n))
    if redraw_ui then redraw_ui() end
end

local function edit_nearest(text)
    local idx = nearest_index()
    if not idx then
        notify(string.format('附近 %g 秒内没有标记（当前共 %d 条）', NEAREST_WINDOW, #S.markers))
        return
    end
    local m = S.markers[idx]
    if UNDO then UNDO.push('改正文') end
    m.comment = trim(text or '')          -- 只改正文；name 列留空
    save_sidecar()
    update_overlay()
    notify(string.format('已更新 %s：%s', to_timecode(m.t, get_fps() or 25), m.comment))
    if redraw_ui then redraw_ui() end
end

----------------------------------------------------------------------
-- 输入框：mpv 内置（≥0.38）；老版本用内置 Python 兜底
----------------------------------------------------------------------

local PY_FALLBACK = [[
import sys
sys.stdout.reconfigure(encoding="utf-8")
import tkinter as tk
prompt = sys.argv[1] if len(sys.argv) > 1 else ""
default = sys.argv[2] if len(sys.argv) > 2 else ""
root = tk.Tk()
root.title("Source Markers")
root.attributes("-topmost", True)
root.resizable(False, False)
tk.Label(root, text=prompt, anchor="w", justify="left", wraplength=520).pack(fill="x", padx=14, pady=(14, 4))
var = tk.StringVar(value=default)
entry = tk.Entry(root, textvariable=var, width=64)
entry.pack(padx=14, pady=4)
entry.focus_set()
entry.select_range(0, "end")
result = {"text": None}
def ok(*_):
    result["text"] = var.get()
    root.destroy()
def cancel(*_):
    root.destroy()
bar = tk.Frame(root)
bar.pack(pady=(4, 14))
tk.Button(bar, text="确定", width=10, command=ok).pack(side="left", padx=6)
tk.Button(bar, text="取消", width=10, command=cancel).pack(side="left", padx=6)
root.bind("<Return>", ok)
root.bind("<Escape>", cancel)
root.mainloop()
sys.stdout.write(result["text"] if result["text"] is not None else "")
]]

local function helper_path()
    if o.helper and o.helper ~= '' and file_exists(o.helper) then return o.helper end
    local dir = mp.get_script_directory and mp.get_script_directory() or nil
    if dir then
        local p = dir .. '\\ask_text.py'
        if file_exists(p) then return p end
    end
    -- 兜底脚本落点：TEMP（os.getenv 最可靠）。注意 mpv 的 ~~temp 不带斜杠时不会被展开，
    -- 而带斜杠在本机又解析为空串，所以这里不用它。
    local tmpdir = os.getenv('TEMP') or os.getenv('TMP')
    if not tmpdir or tmpdir == '' then
        msg.warn('取不到 TEMP 目录，无法写出兜底输入框脚本')
        return nil
    end
    local tmp = tmpdir .. '\\source_markers_ask_text.py'
    if read_file(tmp) ~= PY_FALLBACK then
        local ok, err = write_file_atomic(tmp, PY_FALLBACK)
        if not ok then
            msg.warn('写不出兜底输入框脚本：' .. tostring(err))
            return nil
        end
    end
    return tmp
end

-- 返回 true 表示已接管（回调可能异步触发）；false 表示无法弹出输入框
local function ask_text(prompt, default, callback)
    -- mpv 的 mp.input 会先 submit 再 closed（或只 closed），这里做一次性保护
    local answered = false
    local function deliver(text)
        if answered then return end
        answered = true
        if UI_INPUT_HIDDEN then
            UI_INPUT_HIDDEN = false
            input_osc_restore()                      -- P45：mpv 自带 OSC 也恢复
            if redraw_ui then redraw_ui() end        -- 答完立刻把控制栏画回来
        end
        callback(text)
    end
    if input then
        UI_INPUT_HIDDEN = true                       -- P5-1：让开底部，输入框才看得见
        input_osc_hide()                             -- P45：mpv 自带 OSC 一并藏掉
        if SM_TIP_RESET then SM_TIP_RESET() end      -- P37：输入框打开时 tooltip 也收掉（ask_text 在 UI 局部声明之前 ⇒ 走全局钩子）
        if redraw_ui then redraw_ui() end
        input.get({
            prompt = prompt,
            default_text = default or '',
            submit = function(text) deliver(text) end,
            closed = function() deliver(nil) end,
        })
        return true
    end
    local helper = helper_path()
    if not helper then
        notify('无法弹出输入框：' .. (o.python or 'python') .. ' 或 TEMP 不可用（可先按 F10 进标记模式、M 打标记，再手工编辑 sidecar/CSV）')
        return false
    end
    UI_INPUT_HIDDEN = true
    input_osc_hide()
    if redraw_ui then redraw_ui() end
    local args = { o.python or 'python', helper, prompt or '', default or '' }
    mp.command_native_async({
        name = 'subprocess',
        args = args,
        capture_stdout = true,
        capture_stderr = true,
        playback_only = false,
    }, function(success, res)
        if answered then return end
        if success and res and res.stdout and trim(res.stdout) ~= '' then
            deliver(trim(res.stdout))
        else
            local err = res and res.stderr or ''
            msg.warn('输入框兜底失败: ' .. tostring(err))
            notify('无法弹出输入框（可改用 script-message 或 Ctrl+e 指定路径）')
            deliver(nil)
        end
    end)
    return true
end

----------------------------------------------------------------------
-- 导入 / 导出
----------------------------------------------------------------------

local function csv_field(s)
    s = tostring(s or '')
    if s:find('["\r\n,]') then
        return '"' .. s:gsub('"', '""') .. '"'
    end
    return s
end

local function build_csv()
    local lines = { 'time,name,comment,color' }
    for _, m in ipairs(S.markers) do
        lines[#lines + 1] = table.concat({
            time_field(m.t), '', csv_field(m.comment), tostring(normalize_color(m.color)),
        }, ',')
    end
    local body = table.concat(lines, '\r\n') .. '\r\n'
    -- 规范 v1 §1.1：写入方默认带 UTF-8 BOM（Excel 打开中文不乱码）；Pr 面板读取时会剥掉
    if o.csv_bom then body = '\239\187\191' .. body end
    return body
end

-- 默认导出名：<素材名>_markers.csv（**不带时间戳** → 每次导出覆盖，好找、不堆积）。
-- 需要"另存为迭代"时：Ctrl+Shift+E（始终带戳），或把 export_stamp 设成 yes（默认也带戳）。
local function default_export_path(stamp)
    if stamp == nil then stamp = (o.export_stamp == true) end
    local path = mp.get_property('path')
    local dir
    if is_local_file(path) then
        dir = dir_of(path)
    else
        dir = resolve_dir(o.dir)
    end
    if not dir then dir = os.getenv('TEMP') or '.' end
    local base = safe_filename(base_of(mp.get_property('filename') or 'markers'))
    if stamp then
        return string.format('%s\\%s_markers_%s.csv', dir, base, os.date('%Y%m%d-%H%M%S'))
    end
    return string.format('%s\\%s_markers.csv', dir, base)
end

local function export_to(path)
    if not path or trim(path) == '' then
        notify('导出已取消')
        return
    end
    path = trim(path)
    if not path:match('%.csv$') and not path:match('%.json$') then path = path .. '.csv' end
    if #S.markers == 0 then
        notify('还没有标记可导出')
        return
    end
    local csv_path = path:gsub('%.json$', '.csv')
    local json_path = path:gsub('%.csv$', '.json')
    ensure_dir(dir_of(csv_path))
    local ok1, err1 = write_file_atomic(csv_path, build_csv())
    if not ok1 then
        notify('导出失败：' .. tostring(err1))
        msg.error(string.format('导出失败: %s', tostring(err1)))
        return
    end
    local ok2 = write_file_atomic(json_path, json_encode(export_doc()))
    if ok2 and o.hide_export_json then hide_file(json_path) end   -- 默认隐藏，减少目录里的视觉重复
    S.last_export = csv_path
    notify(string.format('已导出 %d 个标记 → %s%s', #S.markers, csv_path,
        o.hide_export_json and '（同名 .json 已设为隐藏）' or ''))
    log('导出 CSV: %s (JSON: %s, ok=%s)', csv_path, json_path, tostring(ok2))
end

local function import_from(path)
    if not path or trim(path) == '' then
        notify('导入已取消')
        return
    end
    path = trim(path)
    local text = read_file(path)
    if not text then
        notify('读不到文件：' .. path)
        return
    end
    local markers, skipped = parse_marker_file(text, get_fps())
    if skipped > 0 then
        msg.warn(string.format('%s 里有 %d 条无法解析的标记，已跳过', path, skipped))
        notify(string.format('跳过 %d 条坏标记', skipped))
    end
    if #markers == 0 then
        notify('没有解析出标记，检查时间列/格式')
        return
    end
    if UNDO then UNDO.push('导入') end
    if o.import_mode == 'append' then
        for _, m in ipairs(markers) do S.markers[#S.markers + 1] = m end
    else
        S.markers = markers
    end
    sort_markers()
    save_sidecar()
    if S.show_list then update_overlay() end
    notify(string.format('已导入 %d 个标记（%s）', #markers, o.import_mode == 'append' and '追加' or '替换'))
    log('已导入 %d 个标记自 %s', #markers, path)
end

-- P41（2027-01-02，用户 m26302）：导入标记 —— 先列同目录「同名 CSV」候选（含另存为迭代的时间戳文件）
--   匹配：文件名以素材名开头、.csv 结尾（大小写不敏感）；<base>_markers.csv 置顶，其余 mtime 新→旧
--   末行「浏览……」→ 手输路径；无候选 / 目录不可读 → 直接落回输入框
function import_pick()   -- 全局名（此处在 UI 表声明之前）
    local path = mp.get_property('path') or ''
    local dir = dir_of(path)
    local base = base_of(path)
    local function manual()
        ask_text('从哪个文件导入？（CSV/TSV/JSON/SRT）', S.last_export or S.sidecar or '', function(text)
            if text == nil then return end
            import_from(text)
        end)
    end
    if not dir or not base or base == '' then manual(); return end
    local files = utils.readdir and utils.readdir(dir, 'files') or nil
    if type(files) ~= 'table' then
        notify('读不到素材目录：' .. tostring(dir))
        manual()
        return
    end
    local bl = base:lower()
    local cand = {}
    for _, name in ipairs(files) do
        local nl = name:lower()
        if nl:sub(1, #bl) == bl and nl:match('%.csv$') then
            local fi = utils.file_info and utils.file_info(dir .. '/' .. name) or nil
            cand[#cand + 1] = { name = name, mtime = (fi and fi.mtime) or 0 }
        end
    end
    if #cand == 0 then
        notify(string.format('同目录没找到 %s*.csv', base))
        manual()
        return
    end
    local top = bl .. '_markers.csv'
    table.sort(cand, function(a, b)
        local at, bt = (a.name:lower() == top), (b.name:lower() == top)
        if at ~= bt then return at end
        if a.mtime ~= b.mtime then return a.mtime > b.mtime end
        return a.name:lower() < b.name:lower()
    end)
    local items = {}
    for _, c in ipairs(cand) do items[#items + 1] = c.name end
    items[#items + 1] = '浏览……'
    local function after(idx)
        if idx == nil then return end
        if idx == #cand + 1 then
            -- 从 input.select 的 closed 回调里不能立刻再开 input.get（mp.input 还占着）→ 延后 80 ms 再弹输入框
            mp.add_timeout(0.08, function() manual() end)
            return
        end
        import_from(dir .. '/' .. cand[idx].name)
    end
    if input and input.select then
        UI_INPUT_HIDDEN = true
        input_osc_hide()
        if redraw_ui then redraw_ui() end
        local done = false
        local function pick(id)
            if done then return end
            done = true
            if UI_INPUT_HIDDEN then
                UI_INPUT_HIDDEN = false
                input_osc_restore()
                if redraw_ui then redraw_ui() end
            end
            after(id)
        end
        input.select({
            prompt = '从哪个文件导入？（同目录同名 CSV）',
            items = items,
            submit = function(id) pick(id) end,
            closed = function() pick(nil) end,
        })
        return
    end
    manual()
end
----------------------------------------------------------------------
-- 界面：帮助浮窗 + 可点击的按钮面板
--
-- 一张动作表同时驱动三样东西：①快捷键注册 ②帮助浮窗内容 ③按钮面板，
-- 所以帮助里写的键位永远等于真正注册的键位，不会再出现"文档和实现对不上"。
----------------------------------------------------------------------

local SCRIPT_NAME = (mp.get_script_name and mp.get_script_name()) or 'source-markers'
local BIND_PREFIX = SCRIPT_NAME .. '/'

-- 动作表与处理函数表：先声明，后填充（帮助/面板/快捷键都读同一份）
local ACTIONS, HANDLERS = {}, {}

-- 第 9 条 r46：时间轴自己的三个键位（默认值；keys.conf 可改）。
-- 单独一张表，**不能进 ACTIONS** —— ACTIONS 同时驱动按钮面板与帮助，塞进去控制栏会多出按钮。
local TL_KEYS = {
    { name = 'tl-zoom-in',  key = 'Alt+=', label = '时间轴放大' },
    { name = 'tl-zoom-out', key = 'Alt+-', label = '时间轴缩小' },
    { name = 'tl-reset',    key = 'Alt+0', label = '时间轴回到整片' },
}

-- ── 第 5 条：键位覆盖表 ────────────────────────────────────────────────
-- 文件：portable_config/script-opts/source-markers-keys.conf
--   一行一条  动作名 = 按键      # 没写的用默认；写 none 表示禁用该键
-- 首次运行会自动生成一份"全注释的默认值清单"当模板。
local KEY_OVERRIDE = {}                     -- 动作名 -> 按键；false=禁用
local KEY_CHECK = { errors = {}, warns = {}, infos = {} }
local KEY_CONF_REL = 'script-opts/source-markers-keys.conf'

-- 注意：--no-config 等情况下 mp.get_property('config') 可能是垃圾值（实测返回 "no"），
-- 直接拼路径会把模板写到相对目录去 —— 所以写文件前必须校验路径。
-- 本脚本自己的目录：Lua 标准库最靠得住（debug.getinfo 的 source 就是 <config>/scripts/xxx.lua）。
-- 实测：mp.get_script_directory 与 mp.get_property('config') 在本机 mpv 上都拿不到值，
-- 所以三个来源依次尝试，并把结果全部打进日志（省得以后再猜）。
local function script_dir_guess()
    -- 直接在函数里取 level 1：包一层闭包会得到 "[C]"（本会话踩过）
    local src = ''
    local info = debug and debug.getinfo and debug.getinfo(1, 'S')
    if type(info) == 'table' and info.source then src = tostring(info.source) end
    local sd = (mp.get_script_directory and mp.get_script_directory()) or ''
    local cd1 = mp.get_property('config-dir') or ''
    local cd2 = mp.get_property('options/config-dir') or ''
    if not KEY_DIR_CACHE then
        msg.verbose('键位目录探测：source=%s | get_script_directory=%s | config-dir=%s | options/config-dir=%s', src, sd, cd1, cd2)
    end
    local from_src = src:gsub('^@', ''):match('^(.*)[\\/][^\\/]*$') or ''
    local cand = {}
    if from_src ~= '' then cand[#cand + 1] = from_src end
    if sd ~= '' then cand[#cand + 1] = sd end
    for _, c in ipairs(cand) do
        local up = c:gsub('[\\/]scripts[\\/]?$', '')
        if up ~= c and up ~= '' then return up end          -- <config>/scripts → <config>
    end
    for _, c in ipairs({ cd1, cd2 }) do
        if c ~= '' and (c:match('^%a:[\\/]') or c:match('^[\\/]')) then
            local up = c:gsub('[\\/]scripts[\\/]?$', '')
            return up
        end
    end
    return nil
end

local function key_conf_dir()
    -- 注意：不要用 file_exists 去验目录 —— 它内部是 io.open，在 Windows 上对目录会失败。
    -- 从脚本路径推出的上一级本身就是真实目录。
    local d = script_dir_guess()
    if d then return d end
    return nil
end
local function key_conf_read_path()
    if mp.find_config_file then
        local p = mp.find_config_file(KEY_CONF_REL)
        if p then return p end
    end
    local base = key_conf_dir()
    if base and file_exists(base .. '/' .. KEY_CONF_REL) then return base .. '/' .. KEY_CONF_REL end
    return nil
end
local function key_conf_write_path()
    local base = key_conf_dir()
    if not base then return nil end
    return base .. '/' .. KEY_CONF_REL
end

local function load_key_overrides()
    KEY_OVERRIDE = {}
    local path = key_conf_read_path()
    if not path then log('键位覆盖表：未找到（用默认键位）'); return end
    local text = read_file(path)
    if not text then log('键位覆盖表：读不出来，用默认键位', path); return end
    local n, bad = 0, 0
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
        local stripped = line:gsub('#.*$', '')
        local s = trim(stripped)
        if s ~= '' then
            local name, key = s:match('^([%w%-%._]+)%s*=%s*(.-)%s*$')
            if name then
                if key == '' or key:lower() == 'none' or key == '-' then
                    KEY_OVERRIDE[name] = false
                else
                    KEY_OVERRIDE[name] = key
                end
                n = n + 1
            else
                bad = bad + 1
                msg.warn('键位表这行看不懂（已忽略）：' .. line)
            end
        end
    end
    log('键位覆盖表：%s（%d 条生效，%d 行看不懂）', path, n, bad)
end

-- 取生效键位：nil=用默认；false → 返回 nil 表示禁用
local function eff_key(name, default)
    local v = KEY_OVERRIDE[name]
    if v == nil then return default end
    if v == false then return nil end
    return v
end

local function key_of(name)
    for _, a in ipairs(ACTIONS) do
        if a.name == name then return a.key end
    end
    return '?'
end

load_key_overrides()   -- 第 5 条：先读键位覆盖表，后面注册绑定时会用它
-- 第 8 条：OSD 样式。style = 'panel'（旧按钮面板）| 'prbar'（Pr 风格控制栏）。
-- panel / bar 是两个样式各自的「是否显示」；互斥由 ui_set_shown() 统一保证。
local UI = { help = false, panel = o.panel == true, hover = nil, hint_shown = false, mode = false,
             style = 'panel', bar = false,
             panel_min = false,    -- 第 9 条 r47：按钮面板"最小化"（缩成左下角一个小方块）
             panel_pos = nil,      -- 第 9 条 r48：按钮面板的自由位置 {x,y}（窗口像素）；nil = 仍按 panel_anchor
             panel_drag = false,   -- 第 9 条 r48：面板拖动状态机（点 ⠿ 抓起 → 再点放下 / ESC 取消）
             panel_drag_from = nil,
             start_marker_mode = false }   -- P39：启动时是否直接进 F10 标记模式（存 ui.json；默认 false = 只读启动）
-- P39（2027-01-01）：三态权限 —— 可写 = F10 标记模式 或 编辑态；只读（默认）下写动作统一提示
UI.can_write = function() return UI.mode == true or UI.edit ~= nil end
UI.readonly_notify = function()
    notify('只读：按 F10 进入标记模式后才能编辑标记')
    msg.verbose('只读拦截：提示（写动作/进编辑被拦）')
    if UI.flash_mode_button then UI.flash_mode_button() end   -- P41：标记模式按钮闪一下
end

----------------------------------------------------------------------
-- P40（2027-01-02）：撤销 / 重做 / 保存（Ctrl+Z / Ctrl+Shift+Z / Ctrl+S）
--   快照式：每步 = S.markers 深拷贝 + 入/出点；最多 50 步（超出丢最旧）。
--   可撤 = 打标记 / 删 / 改色 / 改正文 / 挪帧 / 出入点 / 导入 / 清空 / 清除所选
--   不可撤 = 播放头位置 / 可见范围（时间轴缩放平移）
--   撤销 / 重做：只读态拦并提示；编辑态禁用（无效）。
----------------------------------------------------------------------
UNDO = { stack = {}, redo = {}, max = 50 }

function UNDO.snapshot()
    local copy = {}
    for i, m in ipairs(S.markers) do
        copy[i] = { t = m.t, name = m.name, comment = m.comment, color = m.color }
    end
    return { markers = copy, inf = IN_FRAME, outf = OUT_FRAME }
end

function UNDO.has(mk)
    for _, x in ipairs(S.markers) do if x == mk then return true end end
    return false
end

function UNDO.apply(snap)
    S.markers = {}
    for i, m in ipairs(snap.markers) do
        S.markers[i] = { t = m.t, name = m.name, comment = m.comment, color = m.color }
    end
    IN_FRAME, OUT_FRAME = snap.inf, snap.outf
    sort_markers()
    if UI.edit and not UNDO.has(UI.edit) then UI.edit = nil end
    if UI.tl_sel and not UNDO.has(UI.tl_sel) then UI.tl_sel = nil end
    save_sidecar()
    if S.show_list then update_overlay() end
    if redraw_ui then redraw_ui() end
end

UNDO.push = function(label)
    local snap = UNDO.snapshot()
    snap.label = label or '修改'
    UNDO.stack[#UNDO.stack + 1] = snap
    while #UNDO.stack > UNDO.max do table.remove(UNDO.stack, 1) end
    UNDO.redo = {}
    msg.verbose(string.format('撤销栈：入栈 %s（%d/%d）', snap.label, #UNDO.stack, UNDO.max))
end

UNDO.clear = function()
    UNDO.stack = {}
    UNDO.redo = {}
    msg.verbose('撤销栈：已清空')
end

function UNDO.undo()
    if UI.edit then log('撤销：编辑态中禁用（先 Enter 完成 / ESC 取消编辑）'); return end
    if not UI.can_write() then UI.readonly_notify() return end
    local n = #UNDO.stack
    if n == 0 then notify('没有可撤销的'); return end
    local snap = UNDO.stack[n]
    table.remove(UNDO.stack, n)
    local cur = UNDO.snapshot(); cur.label = snap.label
    UNDO.redo[#UNDO.redo + 1] = cur
    UNDO.apply(snap)
    notify(string.format('已撤销：%s（%d/%d）', snap.label, #UNDO.stack, UNDO.max))
    log('撤销：%s（剩 %d 步 / redo %d）', snap.label, #UNDO.stack, #UNDO.redo)
end

function UNDO.redo_op()
    if UI.edit then log('重做：编辑态中禁用（先 Enter 完成 / ESC 取消编辑）'); return end
    if not UI.can_write() then UI.readonly_notify() return end
    local n = #UNDO.redo
    if n == 0 then notify('没有可重做的'); return end
    local snap = UNDO.redo[n]
    table.remove(UNDO.redo, n)
    local cur = UNDO.snapshot(); cur.label = snap.label
    UNDO.stack[#UNDO.stack + 1] = cur
    while #UNDO.stack > UNDO.max do table.remove(UNDO.stack, 1) end
    UNDO.apply(snap)
    notify(string.format('已重做：%s（%d/%d）', snap.label, #UNDO.stack, UNDO.max))
    log('重做：%s（stack %d / redo %d）', snap.label, #UNDO.stack, #UNDO.redo)
end

function UNDO.save()
    save_sidecar()
    notify('已保存 sidecar')
    log('保存：%s', sidecar_path() or '?')
end

-- P41（2027-01-02）：只读态点了置灰按钮 → 标记模式按钮闪一下（0.5 s 亮蓝）
UI.mode_flash_until = 0
UI.flash_mode_button = function()
    UI.mode_flash_until = mp.get_time() + 0.5
    if redraw_ui then redraw_ui() end
    mp.add_timeout(0.55, function()
        UI.mode_flash_until = 0
        if redraw_ui then redraw_ui() end
    end)
end
-- 第 9 条 r48：上次渲染出的面板几何 {x,y,w,h} 存在 UI.panel_geom 里 —— 主 chunk 的局部变量已到
-- Lua 5.1 的 200 个上限（:4472 报 "main function has more than 200 local variables"），新东西不能再开 local
local PANEL_BUTTONS = {}          -- 渲染后填充：{name,label,x,y,w,h,section}
local PRBAR_BUTTONS = {}          -- 第 8 条：控制栏按钮的命中框（渲染后填充）
local SIDE_PADDING = 40

local function new_overlay()
    if mp.create_osd_overlay then return mp.create_osd_overlay('ass-events') end
    return {
        data = '', res_x = 0, res_y = 0,
        update = function(self) mp.set_osd_ass(self.res_x, self.res_y, self.data) end,
    }
end
local overlay_help = new_overlay()
local overlay_panel = new_overlay()
local overlay_bar = new_overlay()          -- 第 8 条：Pr 风格控制栏
local overlay_tl = new_overlay()           -- 第 9 条：可缩放时间轴
UI.overlay_tip = new_overlay()            -- P37：标记悬停 tooltip（后分配 ⇒ 盖在时间轴之上）
UI.overlay_tip.z = 100                     -- 必须高于时间轴/徽标（实测 z=0 时时间轴深色底把 tooltip 上半截盖掉）

local function osd_size()
    local w, h = 1280, 720
    if mp.get_osd_size then
        local ow, oh = mp.get_osd_size()
        w = tonumber(ow) or w
        h = tonumber(oh) or h
    end
    if w <= 0 then w = 1280 end
    if h <= 0 then h = 720 end
    return w, h
end

local function ui_font()
    local _, h = osd_size()
    -- 上限 26 只对 1080p 以内合适：h 是**物理像素**，1600p 全屏（dpi 1.75）理论值 41，
    -- 截到 26 等于 14.9 逻辑 px，比 1080p@100% 的 26 还小一圈（P7 实测）。
    -- 抬到 34 = 19.4 逻辑 px，与 1080p 的观感对齐。
    return math.max(14, math.min(34, math.floor(h * 0.026 + 0.5)))
end

local function set_overlay(ov, lines, w, h)
    ov.res_x = w
    ov.res_y = h
    ov.data = lines and table.concat(lines, '\n') or ''
    ov:update()
end

-- ASS 画一个填充矩形（按钮底）
local function rect_line(x, y, w, h, rgb, alpha)
    local c = rgb or '&H2A2A2A&'
    return string.format(
        '{\\an7\\pos(%d,%d)\\p1\\bord0\\shad0\\1c%s\\alpha&H%s&}m 0 0 l %d 0 l %d %d l 0 %d{\\p0}',
        x, y, c, alpha or '30', w, w, h, h)
end

local function text_line(x, y, size, color, s, bold, outline_color, outline_size)
    return string.format('{\\an7\\pos(%d,%d)\\fs%d\\bord%d\\shad0\\1c%s\\3c%s%s}%s',
        x, y, size, outline_size or 2, color or '&HFFFFFF&', outline_color or '&H000000&',
        bold and '\\b1' or '', ass_escape(s))
end
-- P38（2026-12-28）：徽标里的「颜色单字按标记原色着色」
--   · 颜色名（绿/红/紫/橙/黄/白/蓝/青）都是**单个汉字**（3 字节、视觉 2 单位、badge_text_px 14.8px@19）
--   · 占位字 U+E000（EE 80 80）同宽同单位 ⇒ 折行、框宽测量与真字完全一致，折完再把占位换成「内联 \1c 覆写 + 真字」
UI.badge_color_slot = '\238\128\128'      -- U+E000（PUA），只在本文件内部当占位用
-- text_line 的 raw 版：body 是已拼好的 ASS 正文（普通片段由调用方 ass_escape），用于带内联着色标签的行
UI.text_line_markup = function(x, y, size, color, body, bold, outline_color, outline_size)
    return string.format('{\\an7\\pos(%d,%d)\\fs%d\\bord%d\\shad0\\1c%s\\3c%s%s}%s',
        x, y, size, outline_size or 2, color or '&HFFFFFF&', outline_color or '&H000000&',
        bold and '\\b1' or '', body)
end

-- 色块上的文字：按亮度选黑/白，并用反色描边，保证任何颜色上都看得清
local function swatch_colors(idx)
    local c = COLORS[idx] or COLORS[1]
    local r, g, b = c.rgb[1] / 255, c.rgb[2] / 255, c.rgb[3] / 255
    local lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
    if lum > 0.6 then return '&H000000&', '&HFFFFFF&' end   -- 浅色块：黑字白边
    return '&HFFFFFF&', '&H000000&'                          -- 深色块：白字黑边
end

-- 中文/多字节字符按 2 个宽度估算（LuaJIT 没有 utf8 库，所以按字节判断 UTF-8 长度）
local function visual_width(s)
    local n, i = 0, 1
    while i <= #s do
        local b = s:byte(i)
        if b < 0x80 then
            n = n + 1
            i = i + 1
        else
            local len = 2
            if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 end
            n = n + 2
            i = i + len
        end
    end
    return n
end

-- 第 9 条 r48：面板/标题文字的**像素**宽度。按字符类别分别给 em 系数，全部是截图实测值：
--   汉字与全角字母 0.77 em（26 px 字号实测 20 px、17 px 字号实测 13 px）
--   ASCII 0.62 em（大写字母偏宽；visual_width 记 1 单位 = 0.385 em 会低估 "OSD" 这类）
--   空格 0.25 em、全角标点（UTF-8 前缀 EF BC / E3 80）0.5 em
-- visual_width 的「单位」口径留给折行用，这里算的是真正要占的像素，两者不能混。
UI.label_px = function(s, size)
    local px, i = 0, 1
    while i <= #s do
        local b = s:byte(i)
        if b < 0x80 then
            px = px + ((b == 32) and 0.25 or 0.62) * size
            i = i + 1
        else
            local len = 3
            if b >= 0xF0 then len = 4
            elseif b >= 0xC0 and b < 0xE0 then len = 2 end
            local punct = (b == 0xEF and s:byte(i+1) == 0xBC) or (b == 0xE3 and s:byte(i+1) == 0x80)
            px = px + (punct and 0.5 or 0.77) * size
            i = i + len
        end
    end
    return math.floor(px + 0.5)
end

-- P34（2026-12-27，用户称 P5）：徽标（标记模式 / 编辑态）的**逐字符**宽度（px @ fs19 粗体，mpv 默认 OSD 字体）。
-- 实测：95 个可打印 ASCII 各重复 20 次渲染成网格量宽（_tmp/wtest2*），汉字 / 全角标点 / 符号另测。
-- 为什么不用 UI.label_px：它对徽标这种 ASCII 多的行高估 ~20%（实测 517 px 估 617）⇒ 框会再次显得空。
UI.ascii_px19 = {   -- 字节 33..126（'!'..'~'）逐字符 advance；下标 = 字节 - 32
    5.4, 7.95, 9.35, 9.3, 15, 12.1, 3.85, 5.5, 5.5, 6.5, 9.8, 4.6, 5.55, 4.6, 4.7, 9.25,   -- !"#$%&'()*+,-./0
    8.3, 9.25, 9.3, 9.35, 9.3, 9.3, 10.85, 9.3, 9.3, 5.4, 5.4, 9.8, 9.8, 9.8, 10.25, 16.4,   -- 123456789:;<=>?@
    12.2, 12.1, 12.1, 12.1, 11.2, 10.25, 13.05, 12.1, 4.6, 9.3, 12.1, 10.25, 14, 12.1, 13.1, 11.2,   -- ABCDEFGHIJKLMNOP
    13.1, 12.1, 11.2, 10.25, 12.1, 11.35, 15.95, 11.25, 11.3, 10.3, 5.5, 8.5, 8.4, 9.75, 9.35, 5.45,   -- QRSTUVWXYZ[\\]^_`
    9.3, 10.25, 9.3, 10.25, 9.3, 5.6, 10.25, 10.25, 4.6, 4.7, 9.3, 4.6, 14.95, 10.25, 10.25, 10.25,   -- abcdefghijklmnop
    10.25, 6.5, 9.3, 5.55, 10.2, 9.3, 13.15, 9.3, 9.3, 8.45, 6.5, 4.5, 6.5, 9.8,   -- qrstuvwxyz{|}~
}
UI.badge_text_px = function(s, size)
    local px, i, w = 0, 1, UI.ascii_px19
    while i <= #s do
        local b = s:byte(i)
        if b < 0x80 then
            if b == 32 then px = px + 4.4 else px = px + (w[b - 32] or 9.3) end
            i = i + 1
        elseif b == 0xC2 and s:byte(i + 1) == 0xB7 then px = px + 5.2; i = i + 2          -- ·
        elseif b == 0xC2 and s:byte(i + 1) == 0xB1 then px = px + 9.2; i = i + 2          -- ±
        elseif b == 0xE2 and s:byte(i + 1) == 0x80 and s:byte(i + 2) == 0xA6 then
            px = px + 16.5; i = i + 3                                                       -- …
        elseif b == 0xE2 then px = px + 16; i = i + 3                                     -- → ▶ 等
        else
            local len = 3
            if b >= 0xF0 then len = 4 elseif b >= 0xC0 and b < 0xE0 then len = 2 end
            local fullp = (b == 0xEF and s:byte(i + 1) == 0xBC) or (b == 0xE3 and s:byte(i + 1) == 0x80)
            px = px + (fullp and 13.7 or 14.8)
            i = i + len
        end
    end
    return px * ((size or 19) / 19)
end

-- 文本折行：先按显式 "\n" 切成段落，再按视觉宽度折（视觉宽度用上面的 visual_width 口径）。
-- 4(c) 修复：帮助里有些说明比面板框还宽（F10 那条最明显），原先一行画出去会被裁掉/溢出。
local function wrap_visual(s, max_units)
    local out = {}
    if max_units and max_units > 0 then
        for para in (s .. '\n'):gmatch('([^\n]*)\n') do
            local cur, curw, i = '', 0, 1
            while i <= #para do
                local b = para:byte(i)
                local len, w = 1, 1
                if b >= 0xF0 then len, w = 4, 2
                elseif b >= 0xE0 then len, w = 3, 2
                elseif b >= 0xC0 then len, w = 2, 2 end
                local ch = para:sub(i, i + len - 1)
                if curw + w > max_units and cur ~= '' then
                    out[#out + 1] = cur
                    cur, curw = ch, w
                else
                    cur = cur .. ch
                    curw = curw + w
                end
                i = i + len
            end
            if cur ~= '' then out[#out + 1] = cur end
        end
    else
        out[1] = s
    end
    if #out == 0 then out[1] = '' end
    return out
end
-- P28 样例（2026-12-27）：F1 帮助改为「6 组分栏折叠」——
--   标记 / 文件 / 时间轴 / 标记模式·编辑态 / 界面·OSD / 调试
-- 组标题行可点击展开 / 收起（手风琴：一次只展开一组，保证窗口放得下）；默认全部折叠。
-- 组内键位串用 ACTIONS[].key（已按 keys.conf 生效）与 eff_key 现场拼，不写死键名；
-- 鼠标动作 / 模式键 / 编辑键不在 ACTIONS 里，是文字常量。
UI.help_build = function()
    local by = {}
    for _, a in ipairs(ACTIONS) do by[a.name] = a end
    local function r(name)
        local a = by[name]
        if not a then return nil end
        return { key = a.key, help = a.help }
    end
    local function k(key, help) return { key = key, help = help } end
    local function s(text) return { sub = text } end
    local ck = 'Ctrl+0..7'
    if by['color-0'] and by['color-7'] then ck = by['color-0'].key .. ' … ' .. by['color-7'].key end
    local G = {}
    G[#G + 1] = { title = '只读默认（F10 关）', rows = {
        r('toggle-list'), r('next'), r('prev'), r('goto-prompt'),
        r('undo'), r('redo'), r('save'),
        k(ck, string.format('选择标记颜色（当前 %d %s）；0 绿 1 红 2 紫 3 橙 4 黄 5 白 6 蓝 7 青（只读下拦截）', S.color, color_name(S.color))),
        s('只读：可浏览 / 导入导出；新增、修改、删除与编辑态都要先按 F10 进标记模式'),
        s('打标记 M · 改正文 · 删除 → 见下面「标记模式 / 编辑态」组'),
    } }
    G[#G + 1] = { title = '文件（导出 / 导入）', rows = {
        r('export-prompt'), r('export-stamped'), r('export-as'), r('import-prompt'),
    } }
    G[#G + 1] = { title = '时间轴（键盘 + 鼠标）', rows = {
        k(eff_key('tl-zoom-in', 'Alt+=') or '（已禁用）', '时间轴放大（每按一次 ×2）'),
        k(eff_key('tl-zoom-out', 'Alt+-') or '（已禁用）', '时间轴缩小（每按一次 ÷2）'),
        k(eff_key('tl-reset', 'Alt+0') or '（已禁用）', '回到整片（也可双击横轴）'),
        k('滚轮·刻度带', '播放头 ±1 帧（向上 = 后退）｜ Shift 滚轮 ±5 帧 ｜ Ctrl 滚轮 ±1 帧'),
        k('滚轮·控制条', '缩放：裸 ×1.10 / Ctrl ×1.03 / Shift ×1.35 每格（缩后播放头居中）'),
        k('滚轮·画面区', '裸滚轮忽略；Ctrl / Shift 滚轮仍缩放'),
        k('Alt+滚轮', '左右平移 1 px（Shift+Alt+滚轮 5 px）'),
        k('单击刻度带', '跳到该处（吸到帧头）'),
        k('双击横轴', '回到整片'),
        k('点时间码框', '中点 = 播放头时间戳（点击 → 输入时间码跳转）；左 / 右 = 可见范围起点 / 终点（点击 → 输入重定该端）｜2200 = 22s0f，也认 00:00:22:00'),
        k('拖概览条', '点一下抓起 → 移动鼠标 → 再点一下放下；左环 = 起点，右环 = 终点，中段 = 平移'),
        k('抓取中', '任意点击 / 任意插件键 / ESC 放下（SPACE / ENTER / 方向键 / PgUp / PgDn 亦同）'),
    } }
    G[#G + 1] = { title = '标记模式 / 编辑态', rows = {
        k(key_of('marker-mode'), '开关标记模式（默认只读；开启后可写，右下角徽标变成「标记模式」；点该徽标可设「下次启动直接进标记模式」，徽标带锁标）'),
        k('M', '打标记（播放头处；同一帧已有标记则编辑它）'),
        k('Shift+M', '下一个标记（Ctrl+Shift+M = 上一个）'),
        k('Del', '删除标记（离播放头最近）'),
        k('Enter', '从入点播放（区间播放；插件扩展）'),
        k('I / O', '设入点 / 设出点'),
        k('Shift+I / Shift+O', '转到入点 / 出点'),
        k('Ctrl+Shift+I / Ctrl+Shift+O', '清除入点 / 出点'),
        k('Ctrl+Shift+X', '清除入点和出点'),
        k('Ctrl+Alt+M', '清除所选标记（先在时间轴上点盾形选中；没有选中会提示）'),
        k('←/→', '模式态 = mpv 默认跳转：←/→ ±5 秒；Shift+←/→ ±1 秒（不是 ±1 帧）'),
        s('编辑态（F10 下双击盾形进入；同帧已有标记时按 M 进入）'),
        k(', . 或 ← →', '编辑态：挪这条标记 ±1 帧'),
        k('[ ] 或 Shift+←→', '编辑态：挪 ±10 帧'),
        k('0 – 7', '编辑态：改【这条】的颜色（0 绿 … 7 青）'),
        k('T', '编辑态：改正文'),
        k('Del', '编辑态：删除这条'),
        k('Enter', '编辑态：完成（保留改动退出）'),
        k('ESC', '编辑态：取消（回滚到进入编辑态时的样子）'),
        s('开始播放会自动完成并退出编辑态；编辑态中撤销/重做禁用'),
    } }
    G[#G + 1] = { title = '界面 / OSD', rows = {
        r('help'), r('toggle-panel'), r('switch-osd'), r('panel-min'), r('panel-grab'),
        k('F11', '全屏（双击不再切全屏；mpv 自带 f 仍在）'),
        k('控制栏按钮', '左→右：上一个标记 · 打标记 · 下一个标记 · 标记入点 · 标记出点 · 转到入点 · 后退一帧 · 播放/暂停 · 向前一帧 · 转到出点 · 截取当前帧'),
    } }
    G[#G + 1] = { title = '调试', rows = {
        k('Ctrl+Alt+D', '逐帧取证日志开关（写 ~~home/source-markers-dbg.log）'),
        k('keys 消息', 'script-message keys 查看键位表 / 冲突（有错或警告时底线显示）'),
    } }
    return G
end

local function show_help(state)
    UI.help = (state == nil) and (not UI.help) or (state == true)
    local w, h = osd_size()
    if not UI.help then
        mp.set_mouse_area(0, 0, 0, 0, 'sm_help_hit')
        mp.commandv('disable-section', 'sm_help_hit')
        UI.help_hits = nil
        set_overlay(overlay_help, nil, w, h)
        return
    end
    if not UI.help_open then UI.help_open = 0 end
    local G = UI.help_build()
    local base_size = ui_font()
    local x = math.max(SIDE_PADDING, math.floor(w * 0.16))
    local y = math.max(SIDE_PADDING, math.floor(h * 0.08))
    local box_w = math.min(w - 2 * x, math.floor(base_size * 56))
    local fit_bottom = h - 6
    local function layout(scale)
        local size = math.max(11, math.floor(base_size * scale))
        local lh = math.max(1, math.floor(size * 1.5))
        local col_x = x + math.floor(size * 9.6)
        local text_units = math.max(8, math.floor(2 * (x - 12 + box_w - col_x) / size))
        local lines, hits = {}, {}
        local right = x           -- P28：按实际最长行收紧框宽（原先 box_w 固定，右侧大片留白）
        -- 实测：含「——」的行 UI.label_px 低估 ~5%（L1 估 624 实际 656 px，其余行 ±3%）→ 统一 ×1.07 + 6 px 留保险
        local function note(t, x0, sz)
            local e = x0 + UI.label_px(t, sz) * 1.07 + 6
            if e > right then right = e end
        end
        local cy = y
        local ttl = 'Source Markers — 快捷键帮助'
        lines[#lines + 1] = text_line(x, cy, size + 2, '&H4DE0FF&', ttl, true)
        note(ttl, x, size + 2)
        cy = cy + lh
        local sub = '点分组标题展开 / 收起（一次一组） · ' .. key_of('help') .. ' 关闭'
        for _, part in ipairs(wrap_visual(sub, text_units)) do
            lines[#lines + 1] = text_line(x, cy, size, '&HB0B0B0&', part)
            note(part, x, size)
            cy = cy + lh
        end
        for gi, g in ipairs(G) do
            local opened = (UI.help_open == gi)
            local head = (opened and '▾ ' or '▸ ') .. tostring(gi) .. '. ' .. g.title
                .. (opened and '' or string.format('（%d 条）', #g.rows))
            lines[#lines + 1] = text_line(x, cy, size, opened and '&H4DE0FF&' or '&HBFE6FF&', head, opened)
            note(head, x, size)
            hits[#hits + 1] = { y0 = cy - 2, y1 = cy + lh - 4, i = gi }
            cy = cy + lh
            if opened then
                for _, r in ipairs(g.rows) do
                    if r.sub then
                        for _, part in ipairs(wrap_visual(r.sub, text_units)) do
                            lines[#lines + 1] = text_line(x, cy, size, '&H9CD8E8&', part)
                            note(part, x, size)
                            cy = cy + lh
                        end
                    else
                        local kt = string.format('%-10s', r.key)
                        lines[#lines + 1] = text_line(x + math.floor(size * 0.6), cy, size, '&H9CD8E8&', kt)
                        note(kt, x + math.floor(size * 0.6), size)
                        for _, part in ipairs(wrap_visual(r.help or '', text_units)) do
                            lines[#lines + 1] = text_line(col_x, cy, size, '&HFFFFFF&', part)
                            note(part, col_x, size)
                            cy = cy + lh
                        end
                    end
                end
            end
        end
        local box_h = cy - y + 16
        -- P28：框宽跟着内容走 —— 最右文本 + 24 px 右留白，再与窗口可用的 w−2x 夹一下
        local need_w = math.max(160, math.min(w - 2 * x, math.floor(right - (x - 12) + 24)))
        return size, lh, lines, hits, box_h, need_w
    end
    local scale = 1.0
    local size, lh, lines, hits, box_h, draw_w = layout(scale)
    for _ = 1, 8 do
        if y - 12 + box_h <= fit_bottom then break end
        scale = scale * 0.88
        size, lh, lines, hits, box_h, draw_w = layout(scale)
    end
    table.insert(lines, 1, rect_line(x - 12, y - 12, draw_w, box_h, '&H1C1C1C&', '20'))
    UI.help_hits = hits
    mp.commandv('define-section', 'sm_help_hit', 'mbtn_left script-binding ' .. BIND_PREFIX .. 'help-click', 'force')
    mp.commandv('enable-section', 'sm_help_hit')
    mp.set_mouse_area(x - 12, y - 12, x - 12 + draw_w, y - 12 + box_h, 'sm_help_hit')
    set_overlay(overlay_help, lines, w, h)
end

UI.help_toggle = function(i)
    UI.help_open = (UI.help_open == i) and 0 or i
    show_help(true)
end

-- 折叠标题的点击：整块帮助面板一个 section，按 mouse-pos 的 y 落在哪个组标题行分派。
mp.add_key_binding(nil, 'help-click', function()
    if not UI.help or not UI.help_hits then return end
    local p = mp.get_property_native('mouse-pos')
    if not p or not p.y then return end
    msg.verbose(string.format('help-click x=%s y=%s', tostring(p.x), tostring(p.y)))
    for _, hh in ipairs(UI.help_hits) do
        if p.y >= hh.y0 and p.y <= hh.y1 then
            msg.verbose(string.format('help-click → group %d（行 y %s~%s）', hh.i, tostring(hh.y0), tostring(hh.y1)))
            UI.help_toggle(hh.i)
            return
        end
    end
end)
-- 自动化取证钩子：script-message help-open N（0 = 全折叠）
mp.register_script_message('help-open', function(i)
    UI.help_open = tonumber(i) or 0
    if UI.help then show_help(true) end
end)

----------------------------------------------------------------------
-- 按钮面板（鼠标可点的 OSD 浮窗）
----------------------------------------------------------------------

UI.panel_sections_off = function()
    for _, b in ipairs(PANEL_BUTTONS) do
        if b.section then
            mp.commandv('disable-section', b.section)
            mp.set_mouse_area(0, 0, 0, 0, b.section)
        end
    end
end

-- 第 9 条 r48：把 ASS 颜色 (&HBBGGRR&) 往它的亮度灰靠拢，keep 越小越灰。
-- 用途：面板拖动中，颜色 0~7 的色块仍然"是它自己那个颜色"，只是降饱和度 ——
-- 直接涂灰会让用户以为颜色索引变了。
UI.dim_ass = function(s, keep)
    local b = tonumber(s:sub(3, 4), 16) or 128
    local g = tonumber(s:sub(5, 6), 16) or 128
    local r = tonumber(s:sub(7, 8), 16) or 128
    local luma = 0.299 * r + 0.587 * g + 0.114 * b
    local function mix(v) return math.max(0, math.min(255, math.floor(luma + (v - luma) * keep + 0.5))) end
    return string.format('&H%02X%02X%02X&', mix(b), mix(g), mix(r))
end

-- 第 9 条 r48：面板位置的**唯一**夹紧口径 —— 背景框是 (left-12, top-10, panel_w+24, total_h+16)，
-- 这里保证整个背景框不出窗口；窗口比面板还小时退化贴左上（下界 > 上界时取上界，不能再往外顶）。
UI.panel_clamp = function(left, top, w, h, pw, ph)
    local pad_l, pad_t = 12, 10
    local maxl = math.max(pad_l, w - pw - pad_l)
    local maxt = math.max(pad_t, h - ph - pad_t)
    left = math.max(pad_l, math.min(math.floor(left + 0.5), maxl))
    top = math.max(pad_t, math.min(math.floor(top + 0.5), maxt))
    return left, top
end

-- 第 9 条 r48：Lua 5.1 单个函数的 upvalue 上限是 60（报错原文
-- "function at line 1947 has more than 60 upvalues"）。render_panel 这几年一直贴着上限，
-- 把常用绘制助手挂到 UI 上按需取 —— UI 本身只占一个名额，换来的是后续功能还有余量。
UI.rect_line, UI.text_line = rect_line, text_line
UI.ass_color, UI.swatch_colors = ass_color, swatch_colors

UI.rect_line, UI.text_line = rect_line, text_line
UI.ass_color, UI.swatch_colors = ass_color, swatch_colors

-- 第 9 条 r48：面板绘制拆成三个顶层函数（panel_place / panel_draw / panel_measure），
-- 由 render_panel 用一个 cfg 表传尺寸与分行。原因：Lua 5.1 单个函数的 upvalue 上限是 60，
-- 嵌套函数要用的外层 local 必须先在 render_panel 里中继成 upvalue，累积后直接超限
-- （报错原文 "function at line 1953 has more than 60 upvalues"）。抽到顶层后它们直接引用
-- main chunk 的 local，把额度还给 render_panel 自己，后续加功能也不会再撞这堵墙。
-- P41（2027-01-02）：hover 小框只给 3 个「复合操作」按钮（每个操作一行，不带键盘快捷键）
UI.PANEL_HOVER_TIPS = {
    add =            { '左键  打标记', 'Alt+左键  打标记 + 正文' },
    ['export-prompt'] = { '左键  覆盖同名导出', 'Alt+左键  另存为迭代（带时间戳）', 'Ctrl+左键  指定路径' },
    ['toggle-list']  = { '左键  标记列表', 'Alt+左键  按序跳转' },
}

-- P41（2027-01-02，实测修正）：面板按钮的 input section —— 只放 mbtn_left。
--   修饰键 + 左键不再写进 section：实测 mpv 对「多个 section 都有 Alt+MBTN_LEFT」不做鼠标区域筛选，
--   永远命中第一个定义的那条（Alt+左键点「标记列表」会被当成「导出标记」的另存迭代）。
--   ⇒ 改成全局绑定 Alt+MBTN_LEFT / Ctrl+MBTN_LEFT + 自己按 mouse-pos 命中 PANEL_BUTTONS（见 panel_mod_click）。
UI.panel_section_def = function(b)
    return 'mbtn_left script-binding ' .. BIND_PREFIX .. b.name
end

-- P41：修饰键 + 左键（面板）—— 全局绑定后按鼠标坐标找按钮
function panel_mod_click(mod)
    if not UI.panel or UI.panel_drag then return end
    local p = mp.get_property_native('mouse-pos')
    if type(p) ~= 'table' or not p.x then return end
    local hit
    for _, b in ipairs(PANEL_BUTTONS) do
        if p.x >= b.x and p.x <= b.x + b.w and p.y >= b.y and p.y <= b.y + b.h then hit = b break end
    end
    if not hit then return end
    local target
    if mod == 'alt' then
        if hit.name == 'add' then target = 'add-prompt'
        elseif hit.name == 'export-prompt' then target = 'export-stamped'
        elseif hit.name == 'toggle-list' then target = 'goto-prompt' end
    elseif mod == 'ctrl' then
        if hit.name == 'export-prompt' then target = 'export-as' end
    end
    if target and HANDLERS[target] then HANDLERS[target]() end
end
mp.add_key_binding('Alt+MBTN_LEFT', 'panel-alt-click', function() panel_mod_click('alt') end)
mp.add_key_binding('Ctrl+MBTN_LEFT', 'panel-ctrl-click', function() panel_mod_click('ctrl') end)

-- P41：单字符符号（? × −）的居中画法：\an5 以按钮中心为锚（\an7 按左上角排会偏）
UI.text_line_c = function(cx, cy, size, color, s, bold, outline_color, outline_size)
    return string.format('{\\an5\\pos(%d,%d)\\fs%d\\bord%d\\shad0\\1c%s\\3c%s%s}%s',
        math.floor(cx + 0.5), math.floor(cy + 0.5), size, outline_size or 2,
        color or '&HFFFFFF&', outline_color or '&H000000&', bold and '\\b1' or '', ass_escape(s))
end

UI.panel_place = function(cfg, lines, buttons, list, y, start_x)
    local size, pad, bh, gap = cfg.size, cfg.pad, cfg.bh, cfg.gap
    local x = start_x or cfg.left
    local WRITE_DIS = { add = true, ['add-prompt'] = true, ['edit-nearest'] = true,
        ['delete-nearest'] = true, undo = true, redo = true }
    for _, a in ipairs(list) do
        if a.gap_before then x = x + a.gap_before end
        local label = a.disp or a.label
        local tw = UI.label_px(label, size)
        local bw = a.icon and bh or (tw + 2 * pad + 2)
        local hovered = (UI.hover == a.name)
        local write_dis = (not UI.can_write()) and (WRITE_DIS[a.name] == true)
        local dis = (UI.panel_drag and a.name ~= 'panel-grab') or write_dis
        buttons[#buttons + 1] = { name = a.name, label = a.label, x = x, y = y, w = bw, h = bh,
            disabled = write_dis, write = write_dis }
        local hov = hovered and not dis
        local bg, alpha = '&H333333&', '35'
        if hov then bg, alpha = (a.hover_bg or '&H3C6E9E&'), '10'
        elseif dis then bg, alpha = '&H333333&', '12' end
        lines[#lines + 1] = UI.rect_line(x, y, bw, bh, bg, alpha)
        local fg, oc = '&HFFFFFF&', '&H000000&'
        if a.fg_dyn == 'current' and not dis then fg = UI.ass_color(S.color) end
        if a.name == 'marker-mode' and not dis then
            local fl = UI.mode_flash_until and mp.get_time() < UI.mode_flash_until
            if UI.mode or fl then fg = '&HFFD050&' end
        end
        if hov and a.hover_fg then fg = a.hover_fg end
        if dis then fg, oc = '&H8A8A8A&', '&H000000&' end
        if a.icon then
            local icon_px = bh - 2 * pad + 2
            local ipx = math.floor(x + (bw - icon_px) / 2)
            for _, poly in ipairs((UI.icons and UI.icons[a.icon]) or {}) do
                lines[#lines + 1] = UI.poly_line(ipx, y + pad - 1, icon_px / 20, fg, '00', poly)
            end
        else
            if a.center then
                lines[#lines + 1] = UI.text_line_c(x + bw / 2, y + bh / 2, size, fg, label, hov, oc)
            else
                lines[#lines + 1] = UI.text_line(x + math.floor((bw - tw) / 2), y + pad, size, fg, label, hov, oc)
            end
        end
        x = x + bw + gap
    end
    return y + bh + gap
end

-- P41：颜色行（前缀 + 8 色块；无数字；块宽 = 字宽 + 2pad + 2；文字居中）
UI.panel_color_row = function(cfg, lines, buttons, left, y, prefix, sel, dis)
    local size, pad, bh, gap = cfg.size, cfg.pad, cfg.bh, cfg.gap
    local cx = left
    local ptw = UI.label_px(prefix, size)
    lines[#lines + 1] = UI.text_line(cx, y + pad, size, '&HFFFFFF&', prefix, false)
    cx = cx + ptw + gap
    for _, a in ipairs(cfg.color_row) do
        local tw = UI.label_px(a.label, size)
        local bw = tw + 2 * pad + 2
        local chosen = (a.color == sel)
        buttons[#buttons + 1] = { name = a.name, label = a.label, x = cx, y = y, w = bw, h = bh, disabled = dis, write = true }
        if chosen then
            lines[#lines + 1] = UI.rect_line(cx - 3, y - 3, bw + 6, bh + 6,
                dis and '&H9A9A9A&' or '&HFFFFFF&', '0')
        end
        local swbg = UI.ass_color(a.color)
        if dis then swbg = UI.dim_ass(swbg, 0.28) end
        lines[#lines + 1] = UI.rect_line(cx, y, bw, bh, swbg, chosen and '0' or '40')
        local fg, oc = UI.swatch_colors(a.color)
        if dis then fg, oc = '&H8E8E8E&', '&H000000&' end
        lines[#lines + 1] = UI.text_line(cx + math.floor((bw - tw) / 2), y + pad, size, fg, a.label, chosen and not dis, oc)
        cx = cx + bw + gap
    end
    return cx - gap
end

UI.panel_draw = function(cfg, left, top)
    cfg.left = left
    local size, pad, bh, gap = cfg.size, cfg.pad, cfg.bh, cfg.gap
    local lines, buttons = {}, {}
    local y = top + 4
    local drag = UI.panel_drag
    local x = left + pad
    -- P41：品牌期（首次显示起 3 秒）不画 ⠿，标题只写 Source Markers；之后 ⠿ + 「N 个标记」
    if not cfg.brand then
        local grab_tw = UI.label_px('⠿', size)
        local grab_w = grab_tw + 2 * pad + 2
        buttons[#buttons + 1] = { name = 'panel-grab', label = '⠿', x = x, y = y, w = grab_w, h = bh }
        lines[#lines + 1] = UI.rect_line(x, y, grab_w, bh,
            drag and '&HFFD050&' or '&H333333&', drag and '10' or '35')
        lines[#lines + 1] = UI.text_line_c(x + grab_w / 2, y + bh / 2, size,
            drag and '&HFFFFFF&' or '&HCCCCCC&', '⠿', drag, drag and '&H101418&' or nil)
        x = x + grab_w + gap
    end
    local title_txt = drag and '移动中 · 点 ⠿ 或停 0.6s 放下 · ESC 取消' or cfg.title
    local title_w = math.ceil(UI.badge_text_px(title_txt, size)) + 2 * pad
    lines[#lines + 1] = UI.text_line(x, y + pad, size,
        drag and '&HFFD050&' or '&H4DE0FF&', title_txt, true)
    x = x + title_w + gap
    if not drag then
        -- P41（用户反馈）：移动面板时把「?」及其后的按钮全部移除，只留 ⠿ + 拖动提示
        UI.panel_place(cfg, lines, buttons, cfg.row_title, y, x)   -- 标题行右侧：? ↶ ↷ 💾 × −
    end
    y = y + bh + gap

    local sw_dis = UI.panel_drag or (not UI.can_write())
    UI.panel_color_row(cfg, lines, buttons, left, y, '默认颜色', S.color, sw_dis)
    y = y + bh + gap

    y = UI.panel_place(cfg, lines, buttons, cfg.row3, y)
    local y4 = y
    local ny = UI.panel_place(cfg, lines, buttons, cfg.row4, y4)
    if cfg.readonly_hint then
        local lastb = buttons[#buttons]
        local hx = lastb and (lastb.x + lastb.w + gap) or left
        local tw = UI.label_px('只读', size)
        lines[#lines + 1] = UI.text_line(hx, y4 + pad, size, '&H9A9A9A&', '只读', false)
        buttons[#buttons + 1] = { name = '__ro_hint', label = '只读', x = hx, y = y4, w = tw, h = bh }
    end
    y = ny

    -- P41 hover 小框（只给复合操作按钮；每个操作一行）
    do
        local tips = cfg.hover_tips and cfg.hover_tips[UI.hover or '']
        if tips and #tips > 0 then
            local hb
            for _, b in ipairs(buttons) do if b.name == UI.hover then hb = b break end end
            if hb then
                local ts = math.max(13, math.floor(size * 0.75))
                local lh2 = math.floor(ts * 1.35)
                local tw2 = 0
                for _, ln in ipairs(tips) do
                    local wln = UI.label_px(ln, ts)
                    if wln > tw2 then tw2 = wln end
                end
                local bw2 = tw2 + 14
                local bh2 = lh2 * #tips + 8
                local tx = hb.x + math.floor(hb.w / 2 - bw2 / 2)
                if tx < 4 then tx = 4 end
                local maxx = (cfg.osd_w or 1280) - 4
                if tx + bw2 > maxx then tx = maxx - bw2 end
                local ty = hb.y - bh2 - 5
                if ty < 4 then ty = hb.y + hb.h + 5 end
                lines[#lines + 1] = UI.round_rect_line(tx, ty, bw2, bh2, 4, '&H141414&', '12')
                for i, ln in ipairs(tips) do
                    lines[#lines + 1] = UI.text_line(tx + 7, ty + 4 + (i - 1) * lh2, ts, '&HFFFFFF&', ln, false)
                end
            end
        end
    end
    return lines, buttons
end

-- 首遍（left/top 取 0）：只量内容宽高
UI.panel_measure = function(cfg)
    local _, bs = UI.panel_draw(cfg, 0, 0)
    local pw, ph = 0, 0
    for _, b in ipairs(bs) do
        if b.x + b.w > pw then pw = b.x + b.w end
        if b.y + b.h > ph then ph = b.y + b.h end
    end
    return pw + cfg.pad, ph + 4
end

----------------------------------------------------------------------
-- P42（2027-01-02）：编辑态面板（4 行，行高不变）
--   行1: 正在编辑：n/n 时间码 颜色名      [完成]（贴右）
--   行2: 编辑颜色 [8 色块]（高亮 = 这条标记的颜色）
--   行3: −10帧 −1帧 +1帧 +10帧（gap 10）  [删除]（贴右）
--   行4: [改正文] 正文：<comment 截断…>
----------------------------------------------------------------------
-- P42：编辑态面板配色（直接写字面量，避免占用顶层 local 名额）

UI.render_edit_panel = function(w, h, size, pad, bh, gap)
    local m = UI.edit
    if not m then return end
    local total = #S.markers
    local idx = 1
    for i, x in ipairs(S.markers) do if x == m then idx = i break end end
    local seg1 = '正在编辑：'
    local seg2 = string.format('%d/%d', idx, total)
    local seg3 = UI.edit_tc and UI.edit_tc(m.t) or tostring(m.t)
    local seg4 = color_name(m.color or 0)
    local gapx = math.floor(size * 0.6)
    local donew = UI.label_px('完成', size) + 2 * pad + 2
    local delw = UI.label_px('删除', size) + 2 * pad + 2
    local r1 = pad + math.ceil(UI.badge_text_px(seg1, size)) + math.ceil(UI.badge_text_px(seg2, size))
        + gapx + math.ceil(UI.badge_text_px(seg3, size)) + gapx + math.ceil(UI.badge_text_px(seg4, size))
        + gap + donew
    -- P42：编辑面板的色块用 edit-c0..7（改「这条标记」的颜色），不是普通面板的 color-0..7（改默认颜色）
    local color_row = {}
    for i = 0, 7 do color_row[#color_row + 1] = { name = 'edit-c' .. i, label = color_name(i), color = i } end
    local colw = UI.label_px('编辑颜色', size) + gap
    for i = 0, 7 do colw = colw + UI.label_px(color_name(i), size) + 2 * pad + 2 + gap end
    colw = colw - gap
    local fgap = 10
    local frames = { { 'edit-back10', '−10帧' }, { 'edit-back1', '−1帧' }, { 'edit-fwd1', '+1帧' }, { 'edit-fwd10', '+10帧' } }
    local r3 = 0
    for i, f in ipairs(frames) do
        r3 = r3 + UI.label_px(f[2], size) + 2 * pad + 2
        if i < #frames then r3 = r3 + fgap end
    end
    r3 = r3 + gap + delw
    local W = math.max(colw, r1, r3, 120)

    local total_h = bh * 4 + gap * 3 + 8
    local x0 = math.max(SIDE_PADDING, tonumber(o.panel_x) or 40)
    local bottom_opt = tonumber(o.panel_bottom) or 0
    local margin = (bottom_opt > 0) and bottom_opt or math.max(90, math.floor(h * 0.20))
    local anchor = tostring(o.panel_anchor or 'bottom-left')
    local top, left
    local pp = UI.panel_pos
    if type(pp) == 'table' and tonumber(pp[1]) and tonumber(pp[2]) then
        left, top = tonumber(pp[1]), tonumber(pp[2])
    elseif anchor == 'top-left' or anchor == 'top-right' then
        top = math.max(SIDE_PADDING, math.floor(h * 0.06))
        left = (anchor == 'top-right') and math.max(SIDE_PADDING, w - x0 - W) or x0
    else
        top = h - margin - total_h
        left = (anchor == 'bottom-right') and math.max(SIDE_PADDING, w - x0 - W) or x0
    end
    left, top = UI.panel_clamp(left, top, w, h, W, total_h)

    local lines, buttons = {}, {}
    local y = top + 4
    local x = left + pad
    lines[#lines + 1] = UI.text_line(x, y + pad, size, '&H7CFF7C&', seg1, true)
    x = x + math.ceil(UI.badge_text_px(seg1, size))
    lines[#lines + 1] = UI.text_line(x, y + pad, size, '&H7CFF7C&', seg2, true)
    x = x + math.ceil(UI.badge_text_px(seg2, size)) + gapx
    lines[#lines + 1] = UI.text_line(x, y + pad, size, '&H7CFF7C&', seg3, true)
    x = x + math.ceil(UI.badge_text_px(seg3, size)) + gapx
    lines[#lines + 1] = UI.text_line(x, y + pad, size, UI.ass_color(m.color or 0), seg4, true)
    UI.panel_place({ size = size, pad = pad, bh = bh, gap = gap }, lines, buttons,
        { { name = 'edit-commit', label = '完成', hover_fg = '&H7CFF7C&', hover_bg = '&H285A28&' } },
        y, left + W - donew)
    y = y + bh + gap
    UI.panel_color_row({ size = size, pad = pad, bh = bh, gap = gap, color_row = color_row },
        lines, buttons, left, y, '编辑颜色', m.color or 0, false)
    y = y + bh + gap
    local fr = {}
    for _, f in ipairs(frames) do fr[#fr + 1] = { name = f[1], label = f[2] } end
    UI.panel_place({ size = size, pad = pad, bh = bh, gap = fgap }, lines, buttons, fr, y, left)
    UI.panel_place({ size = size, pad = pad, bh = bh, gap = gap }, lines, buttons,
        { { name = 'edit-delete', label = '删除', hover_fg = '&H5A5AFF&', hover_bg = '&H282878&' } },
        y, left + W - delw)
    y = y + bh + gap
    local twe = UI.label_px('改正文', size)
    local bwe = twe + 2 * pad + 2
    UI.panel_place({ size = size, pad = pad, bh = bh, gap = gap }, lines, buttons,
        { { name = 'edit-text', label = '改正文' } }, y, left)
    local tx = left + bwe + gap
    local base = '正文：'
    local bw_base = UI.label_px(base, size)
    lines[#lines + 1] = UI.text_line(tx, y + pad, size, '&HFFFFFF&', base, false)
    local avail = (left + W) - (tx + bw_base)
    local comment = tostring(m.comment or '')
    if comment == '' then comment = '（无正文）' end
    local ellw = UI.label_px('…', size)
    local shown, i = '', 1
    while i <= #comment do
        local b = comment:byte(i)
        local len = 1
        if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
        local ch = comment:sub(i, i + len - 1)
        if UI.label_px(shown .. ch, size) + ellw > avail then break end
        shown = shown .. ch
        i = i + len
    end
    local trunc = (i <= #comment) and (shown .. '…') or shown
    lines[#lines + 1] = UI.text_line(tx + bw_base, y + pad, size, '&HFFFFFF&', trunc, false)

    table.insert(lines, 1, UI.rect_line(left - 12, top - 10, W + 24, total_h + 16, '&H141414&', '25'))
    set_overlay(overlay_panel, lines, w, h)
    UI.panel_geom = { x = left, y = top, w = W, h = total_h, min = false, edit = true, osd_w = w, osd_h = h }
    UI.panel_geom_key = nil
    UI.panel_sections_off()
    PANEL_BUTTONS = buttons
    for _, b in ipairs(buttons) do
        b.section = 'sm_panel_' .. b.name:gsub('[^%w]', '_')
        mp.commandv('define-section', b.section,
            'mbtn_left script-binding ' .. BIND_PREFIX .. b.name, 'force')
        mp.commandv('enable-section', b.section)
        mp.set_mouse_area(b.x, b.y, b.x + b.w, b.y + b.h, b.section)
    end
end

local function render_panel()
    local w, h = osd_size()
    if not UI.panel then
        UI.panel_sections_off()
        PANEL_BUTTONS = {}
        set_overlay(overlay_panel, nil, w, h)
        return
    end

    local size = ui_font()
    local pad = math.max(6, math.floor(size * 0.4))
    local bh = size + 2 * pad                       -- 按钮高
    local gap = math.max(4, math.floor(size * 0.35))

    -- 第 9 条 r47：最小化 —— 整块面板只剩左下角一个小方块（里面是 ＋），点它还原。
    -- 用与正常面板同一套 PANEL_BUTTONS + input section 机制，所以鼠标区域照旧由本函数末尾注册。
    if UI.panel_min then
        local bw = math.max(26, bh)
        local bx = math.max(10, math.floor(SIDE_PADDING / 2))
        local by = h - bw - math.max(24, math.floor(h * 0.06))
        local hovered = (UI.hover == 'panel-min')
        local lines = {
            UI.rect_line(bx, by, bw, bw, hovered and '&H3C6E9E&' or '&H333333&', hovered and '10' or '35'),
            UI.text_line(bx + pad, by + math.floor((bw - size) / 2), size, '&HFFFFFF&', '＋', hovered),
        }
        set_overlay(overlay_panel, lines, w, h)
        local b = { name = 'panel-min', label = '＋', x = bx, y = by, w = bw, h = bw }
        UI.panel_geom = { x = bx, y = by, w = bw, h = bw, min = true }
        UI.panel_sections_off()          -- 第 9 条 r48：别让最小化前的按钮命中区残留
        PANEL_BUTTONS = { b }
        b.section = 'sm_panel_panel_min'
        mp.commandv('define-section', b.section, 'mbtn_left script-binding ' .. BIND_PREFIX .. b.name, 'force')
        mp.commandv('enable-section', b.section)
        mp.set_mouse_area(b.x, b.y, b.x + b.w, b.y + b.h, b.section)
        return
    end
    -- P42：编辑态 → 专用 4 行面板（状态行 / 编辑颜色 / 挪帧+删除 / 改正文+正文）
    if UI.edit then
        return UI.render_edit_panel(w, h, size, pad, bh, gap)
    end
    local x0 = math.max(SIDE_PADDING, tonumber(o.panel_x) or 40)
    -- P41（2027-01-02）新布局：显式行表（不再从 ACTIONS 顺序自动切分）
    local byname = {}
    for _, a in ipairs(ACTIONS) do byname[a.name] = a end
    local function btn(name, extra)
        local a = byname[name]
        if not a then return nil end
        local t = {}
        for k, v in pairs(a) do t[k] = v end
        if extra then for k, v in pairs(extra) do t[k] = v end end
        return t
    end
    local color_row = {}
    for _, a in ipairs(ACTIONS) do if a.color then color_row[#color_row + 1] = a end end
    local row_title = { btn('help', { disp = '?', center = true }), btn('undo', { icon = 'undo' }),
        btn('redo', { icon = 'redo' }), btn('save', { icon = 'save' }),
        btn('toggle-panel', { disp = '×', center = true }), btn('panel-min', { disp = '−', center = true }) }
    local row_main = { btn('prev'), btn('add', { fg_dyn = 'current' }), btn('next'),
        btn('delete-nearest', { gap_before = 24 }) }
    local row_extra = { btn('toggle-list'), btn('import-prompt'), btn('export-prompt'), btn('marker-mode') }

    -- P41：首次显示起 3 秒为品牌期（无 ⠿、标题只写 Source Markers），之后「N 个标记」
    if not UI.brand_at then
        UI.brand_at = mp.get_time()
        mp.add_timeout(3.05, function()
            if UI.panel and not UI.edit then render_panel() end
        end)
    end
    local brand = (mp.get_time() - (UI.brand_at or 0)) < 3.0
    local title = brand and 'Source Markers' or string.format('%d 个标记', #S.markers)

    -- 竖向位置：默认自动抬到 mpv 进度条（OSC）上方；行高按 4 行算，正式值在量完内容后修正
    local total_h = bh * 4 + gap * 5 + 8

    -- 第 9 条 r48：布局在 panel_draw 里按「按钮右边界」量真实宽度，不再用标签估算公式
    -- （估算值比实际渲染宽 1.5 倍以上 ⇒ 背景框画到窗口外、panel_clamp 以为面板永远比窗口宽、横向拖动失效）。
    -- 先空跑一遍量宽 → 按真实宽度定位并夹紧 → 再正式画一遍。
    local cfg = { size = size, pad = pad, bh = bh, gap = gap, title = title,
        row_main = row_main, row_extra = row_extra, color_row = color_row, row_title = row_title,
        total_h = total_h, brand = brand, osd_w = w, osd_h = h,
        row3 = row_main, row4 = row_extra,
        readonly_hint = (not UI.mode and not UI.edit), hover_tips = UI.PANEL_HOVER_TIPS }
    local panel_w, content_h = UI.panel_measure(cfg)
    -- 第 9 条 r48：面板比窗口还宽时按比例缩字号（按钮矩形由字号算出，所以宽随字号线性缩）。
    -- 缩到 12 px 仍溢出就只能让它溢出（再挤会看不清字），此时夹紧退化为贴左。
    local max_w = math.max(240, w - 24)
    local shrink = 0
    while panel_w > max_w and size > 12 and shrink < 8 do
        shrink = shrink + 1
        -- 每次至少减 1 px：宽度对字号是阶梯函数，纯按比例算可能原地不动
        local ns = math.max(12, math.min(size - 1, math.floor(size * max_w / panel_w)))
        size = ns
        pad = math.max(4, math.floor(size * 0.4))
        bh = size + 2 * pad
        gap = math.max(3, math.floor(size * 0.35))
        total_h = bh * 4 + gap * 5 + 8
        cfg.size, cfg.pad, cfg.bh, cfg.gap, cfg.total_h = size, pad, bh, gap, total_h
        panel_w, content_h = UI.panel_measure(cfg)
    end
    total_h = content_h
    cfg.total_h = total_h

    local bottom_opt = tonumber(o.panel_bottom) or 0
    local margin = (bottom_opt > 0) and bottom_opt or math.max(90, math.floor(h * 0.20))
    local anchor = tostring(o.panel_anchor or 'bottom-left')
    local top, left
    local pp = UI.panel_pos
    if type(pp) == 'table' and tonumber(pp[1]) and tonumber(pp[2]) then
        -- 第 9 条 r48：有自由位置就优先用它（拖动后 / 上次会话记住的位置）
        left, top = tonumber(pp[1]), tonumber(pp[2])
    elseif anchor == 'top-left' or anchor == 'top-right' then
        top = math.max(SIDE_PADDING, math.floor(h * 0.06))
        left = (anchor == 'top-right') and math.max(SIDE_PADDING, w - x0 - panel_w) or x0
    else
        top = h - margin - total_h
        left = (anchor == 'bottom-right') and math.max(SIDE_PADDING, w - x0 - panel_w) or x0
    end
    left, top = UI.panel_clamp(left, top, w, h, panel_w, total_h)
    -- grab 记抓手 ⠿ 的客户区命中框，供取证钩子与日志回显（点击坐标靠它，不靠猜）
    UI.panel_geom = { x = left, y = top, w = panel_w, h = total_h, min = false, osd_w = w, osd_h = h,
        grab = { x = left + pad, y = top + 4, w = UI.label_px('⠿', size) + 2 * pad + 2, h = bh } }

    local lines, buttons = UI.panel_draw(cfg, left, top)
    -- P41：底框左右各 12 px 对称（panel_w 含尾部 pad → 内容右边界 = left + panel_w − pad）
    table.insert(lines, 1, UI.rect_line(left - 12, top - 10, (panel_w - pad) + 24, total_h + 16, '&H141414&', '25'))

    set_overlay(overlay_panel, lines, w, h)

    -- 首帧把面板几何记一次：上机排查与自动化点击都靠它，不靠猜坐标
    -- 位置或尺寸一变就记一行（拖动中不记，抓/放另有专门日志）：
    -- 排查「重启后位置恢复了没有」「窗口变小夹到哪」都靠这条，不靠猜坐标
    local gkey = string.format('%d,%d,%d,%d', left, top, panel_w, total_h)
    if (not UI.panel_drag) and UI.panel_geom_key ~= gkey then
        UI.panel_geom_key = gkey
        local gg = UI.panel_geom and UI.panel_geom.grab
        log('面板几何 面板=%s,%s %sx%s 抓手=%s,%s %sx%s', left, top, panel_w, total_h,
            gg and gg.x or '?', gg and gg.y or '?', gg and gg.w or '?', gg and gg.h or '?')
    end

    -- 注册鼠标区域：每个按钮一个 input section（set_mouse_area 是按 section 生效的）
    -- 第 9 条 r48：先关掉上一轮的所有命中区（拖动时还要靠它把其它按钮整体禁掉）
    UI.panel_sections_off()
    PANEL_BUTTONS = buttons
    for _, b in ipairs(buttons) do
        if b.name ~= '__ro_hint' then
            b.section = 'sm_panel_' .. b.name:gsub('[^%w]', '_')
            mp.commandv('define-section', b.section, UI.panel_section_def(b), 'force')
            -- 拖动中只留抓手可点；P41：只读置灰按钮也注册（点了 → 只读提示 + 标记模式按钮闪一下）
            if (not UI.panel_drag) or b.name == 'panel-grab' then
                mp.commandv('enable-section', b.section)
                mp.set_mouse_area(b.x, b.y, b.x + b.w, b.y + b.h, b.section)
            end
        end
    end
end

-- 第 9 条 r48-3 补丁：鼠标移出窗口就放下（用户 m07069 选的口径：贴边且静止约 0.4 s 判定出窗）。
-- 为什么必须靠定时器：mpv 的 Lua 拿不到「鼠标在窗口外」的信号 —— 鼠标一离开窗口，mpv 就把
-- mouse-pos 钳在窗口边缘（实测注入到窗口外 1300,300，收到的是 700,437 这种贴边值），之后**不再发事件**。
-- 所以「贴边 + 属性值不再变化」只能主动轮询，事件驱动做不到。
UI.panel_drag_timer_disarm = function()
    if UI.drag_edge_timer then UI.drag_edge_timer:kill(); UI.drag_edge_timer = nil end
    UI.drag_edge_at = nil
end
UI.panel_drag_edge_check = function()
    if not UI.panel_drag then UI.panel_drag_timer_disarm(); return end
    -- 判定口径只能用「事件是否停止」，不能用坐标：实测这台机器上 mouse-pos 在窗口内是
    -- 物理像素（逻辑 100,100 报 175,175 = ×1.75），鼠标出窗后却被钳成逻辑像素（报 721,448），
    -- 两套单位混在一起，任何比例/边界比较都会失真。而「出窗后 mpv 不再发 mouse-pos 事件」
    -- 是可靠的：拖动中只要 0.6 s 收不到任何鼠标事件，就当作鼠标已经离开窗口。
    -- 代价：抓着面板原地不动超过 0.6 s 也会被放下（位置保留，可再抓起）。
    -- 抓起后还没动过就不计时：否则点完 ⠿ 停 0.6 s 也会被放下（真人常有点完再瞄一眼的情况）
    local last = UI.drag_last_at
    if not last or not UI.drag_moved then return end
    if mp.get_time() - last >= 0.6 then
        UI.panel_drag_drop('鼠标已停止 0.6 s 或移出窗口')
    end
end
UI.panel_drag_timer_arm = function()
    UI.panel_drag_timer_disarm()
    UI.drag_edge_timer = mp.add_periodic_timer(0.15, function() UI.panel_drag_edge_check() end)
    UI.drag_edge_first = nil
    log('出窗轮询 启动 每 0.15 s')
end
-- 放下（位置保留）。与 ESC 的「取消回原位」相区别：出窗自动放下走这里。
UI.panel_drag_drop = function(reason)
    if not UI.panel_drag then return false end
    UI.panel_drag = false
    UI.panel_drag_from = nil
    UI.panel_drag_off = nil
    UI.panel_drag_timer_disarm()
    if save_ui_state then save_ui_state() end
    notify('面板拖动：' .. (reason or '已放下'))
    render_panel()
    local g = UI.panel_geom
    log('面板拖动 放开（%s；面板 %s,%s）', reason or '手动', g and g.x or '?', g and g.y or '?')
    return true
end
-- 第 9 条 r48：面板拖动状态机。mpv 只给 mouse-down、没有 mouse-up，所以拖动是"点-移动-点"：
-- 点标题行左侧的 ⠿ 抓起（此时其它按钮的 input section 全关，防误触打标记），
-- 再点 ⠿ 放下（或原地停 0.6 s / 鼠标移出窗口自动放下）；ESC 取消并回到抓起前的位置。
-- 位置：必须写在 render_panel 之后 —— 它要调用 render_panel，而 Lua 的局部变量
-- 从声明处才可见，写在前面拿到的是全局 nil（实测报 attempt to call global 'render_panel'）。
UI.panel_grab_toggle = function()
    if UI.panel_drag then
        UI.panel_drag = false
        UI.panel_drag_from = nil
        UI.panel_drag_off = nil
        UI.panel_drag_timer_disarm()
        if save_ui_state then save_ui_state() end       -- R48-4：放下即落盘，重启后还在原位
        notify('面板拖动：已放下')
    else
        -- R48-4 互斥：最小化只剩一个小方块（没有抓手）、面板没开时没有可拖的东西
        if UI.panel_min then
            log('面板拖动 拒绝：最小化状态')
            notify('最小化状态不能拖动面板，先点 ＋ 还原')
            return
        end
        if not UI.panel then
            log('面板拖动 拒绝：面板未显示')
            notify('面板没显示，按 F2 或点显示后再拖')
            return
        end
        local g = UI.panel_geom
        UI.panel_drag = true
        UI.panel_drag_from = g and { x = g.x, y = g.y } or nil
        -- R48-3：记住「面板左上角 相对 鼠标」的偏移，跟随期间保持它，⠿ 才会稳稳钉在鼠标下。
        -- 用 Alt+F3 抓起时鼠标可能不在抓手上面，同样按当前鼠标位置起算（不会跳）。
        local mp_pos = mp.get_property_native('mouse-pos')
        if g and type(mp_pos) == 'table' then
            UI.panel_drag_off = { dx = (tonumber(mp_pos.x) or 0) - g.x,
                                  dy = (tonumber(mp_pos.y) or 0) - g.y }
        else
            UI.panel_drag_off = nil
        end
        UI.drag_last_at = mp.get_time()
        UI.drag_moved = nil
        notify('面板拖动：点 ⠿ 或停 0.6s 放下 · ESC 取消')
        UI.panel_drag_timer_arm()          -- 出窗轮询：0.6 s 收不到鼠标事件就自动放下
    end
    render_panel()
    local g = UI.panel_geom
    log('面板拖动 %s（面板 %s,%s 尺寸 %sx%s；抓手 框=%s,%s %sx%s）',
        UI.panel_drag and '抓起' or '放下', g and g.x or '?', g and g.y or '?',
        g and g.w or '?', g and g.h or '?',
        g and g.grab and g.grab.x or '?', g and g.grab and g.grab.y or '?',
        g and g.grab and g.grab.w or '?', g and g.grab and g.grab.h or '?')
end
UI.panel_grab_cancel = function()
    if not UI.panel_drag then return false end
    UI.panel_drag = false
    if UI.panel_drag_from then UI.panel_pos = { UI.panel_drag_from[1] or UI.panel_drag_from.x,
        UI.panel_drag_from[2] or UI.panel_drag_from.y } end
    UI.panel_drag_from = nil
    UI.panel_drag_off = nil
    UI.panel_drag_timer_disarm()
    if save_ui_state then save_ui_state() end
    notify('已取消拖动，面板回到原位')
    log('面板拖动 取消（回原位）')
    render_panel()
    return true
end

----------------------------------------------------------------------
-- 第 8 条：Pr 源监视器风格控制栏（与 F2 按钮面板互斥；F3 切换样式）
----------------------------------------------------------------------
-- 圆用正 16 边形近似（图标只有 20 单位见方，肉眼与真圆无异）
-- 前后标记：上半箭头、下半盾（**上下叠** —— 与「转到入/出点」那种"括号+箭头"并排的样式区分开，
-- 否则一眼分不清谁是谁；盾沿用「打标记」那个五边形，视觉语言统一）
local SHIELD_SMALL = { 5, 10, 15, 10, 15, 15, 10, 19.5, 5, 15 }

-- n = 分段数（默认 16 够图标用；概览条的圆环在 16 段时弦高差 ≈0.12r，
-- 16 倍放大后会在大圆与外圈交界处显出锯齿轮廓 —— 用户看到"发黑的一点点"就是它）。
local function circle_pts(cx, cy, r, reverse, n)
    local pts = {}
    n = n or 16
    for i = 0, n - 1 do
        local k = reverse and (n - i) or i
        local a = 2 * math.pi * k / n
        pts[#pts + 1] = cx + r * math.cos(a)
        pts[#pts + 1] = cy + r * math.sin(a)
    end
    return pts
end

-- 图标全部是【矢量多边形】（ASS \p1 绘图指令），不依赖字体：换字体/换系统都不会变形。
-- 坐标一律在 20×20 的方格里，渲染时按 icon/20 缩放。
-- P41：圆弧带多边形（撤销/重做图标用）—— 角度按屏幕坐标（0=右，90=下）；返回扁平 xy 表
function arc_band(cx, cy, r_in, r_out, a0, a1, n)
    local t = {}
    for i = 0, n do
        local a = math.rad(a0 + (a1 - a0) * i / n)
        t[#t + 1] = cx + r_out * math.cos(a)
        t[#t + 1] = cy + r_out * math.sin(a)
    end
    for i = n, 0, -1 do
        local a = math.rad(a0 + (a1 - a0) * i / n)
        t[#t + 1] = cx + r_in * math.cos(a)
        t[#t + 1] = cy + r_in * math.sin(a)
    end
    return t
end
function icon_mirror(polys)
    local o = {}
    for i, pl in ipairs(polys) do
        local q = {}
        for j = 1, #pl, 2 do q[j] = 20 - pl[j]; q[j + 1] = pl[j + 1] end
        o[i] = q
    end
    return o
end
ICON_UNDO = {
    arc_band(11.8, 12.0, 3.2, 6.0, 248, 415, 12),   -- 弧：左上 → 顶 → 右 → 右下
    { 1.2, 6.3, 9.6, 0.8, 9.6, 11.8 },               -- 左向箭头（底边贴住弧的起点）
}
ICON_REDO = icon_mirror(ICON_UNDO)
local ICONS = {
    -- 打标记：Pr 的"盾牌"（五边形、底下带尖）
    marker = { { 2, 0, 18, 0, 18, 11, 10, 20, 2, 11 } },
    -- 标记入点 '{'：上下钩朝右、中刺朝左
    brace_in = {
        { 8, 0, 16, 0, 16, 3, 8, 3 }, { 8, 0, 13, 0, 13, 20, 8, 20 },
        { 8, 17, 16, 17, 16, 20, 8, 20 }, { 3, 8.5, 8, 8.5, 8, 11.5, 3, 11.5 },
    },
    -- 标记出点 '}'：上下钩朝左、中刺朝右
    brace_out = {
        { 4, 0, 12, 0, 12, 3, 4, 3 }, { 7, 0, 12, 0, 12, 20, 7, 20 },
        { 4, 17, 12, 17, 12, 20, 4, 20 }, { 12, 8.5, 17, 8.5, 17, 11.5, 12, 11.5 },
    },
    -- 转到入点：'{' + 左向实心箭头
    goto_in = {
        { 2, 0, 5, 0, 5, 20, 2, 20 }, { 2, 0, 8, 0, 8, 2.5, 2, 2.5 },
        { 2, 17.5, 8, 17.5, 8, 20, 2, 20 }, { 14, 2, 6, 10, 14, 18 },
        { 13, 7.5, 20, 7.5, 20, 12.5, 13, 12.5 },
    },
    -- 转到出点：右向实心箭头 + '}'
    goto_out = {
        { 0, 7.5, 7, 7.5, 7, 12.5, 0, 12.5 }, { 6, 2, 14, 10, 6, 18 },
        { 15, 0, 18, 0, 18, 20, 15, 20 }, { 12, 0, 18, 0, 18, 2.5, 12, 2.5 },
        { 12, 17.5, 18, 17.5, 18, 20, 12, 20 },
    },
    -- 后退一帧：左三角 + 竖条（三角的尖必须在左边 —— 第一版把尖画在右边了）
    back1 = { { 11, 2, 0, 10, 11, 18 }, { 14, 2, 18, 2, 18, 18, 14, 18 } },
    -- 向前一帧：竖条 + 右三角
    fwd1 = { { 2, 2, 6, 2, 6, 18, 2, 18 }, { 9, 2, 20, 10, 9, 18 } },
    -- 播放 / 暂停
    play = { { 3, 1, 18, 10, 3, 19 } },
    pause = { { 4, 2, 8, 2, 8, 18, 4, 18 }, { 12, 2, 16, 2, 16, 18, 12, 18 } },
    -- 截取当前帧：相机（机身 + 顶部取景凸起 + 镜头"挖洞"）。
    -- 这三条必须是**同一个 \p1 里的多条子路径**：机身在先、镜头圈反向走后（nonzero 填充规则）
    -- 才能把机身挖出一个圆孔；分成两次绘制的话，孔里露出的是同色的机身 ⇒ 镜头根本看不见（踩过）。
    camera = {
        {
            { 1, 5.5, 19, 5.5, 19, 18, 1, 18 },                        -- 机身
            { 6.5, 2.5, 13.5, 2.5, 13.5, 5.5, 6.5, 5.5 },              -- 顶部取景凸起
            circle_pts(10, 11.75, 3.6, true),                           -- 镜头（反向 ⇒ 挖孔）
        },
    },
    -- 上一个 / 下一个标记：左（右）向块箭头 + 下方小盾
    marker_prev = {
        { 14, 3, 6, 3, 6, 1, 0, 6, 6, 11, 6, 9, 14, 9 },               -- 左向箭头
        SHIELD_SMALL,
    },
    marker_next = {
        { 6, 3, 14, 3, 14, 1, 20, 6, 14, 11, 14, 9, 6, 9 },            -- 右向箭头
        SHIELD_SMALL,
    },
    -- P41（2027-01-02，按用户反馈重画）：撤销 / 重做 = 圆弧弯箭头（粗弧带 + 三角箭头）；保存 = 向下箭头 + 托盘
    undo = ICON_UNDO,
    redo = ICON_REDO,
    save = {
        { 8.3, 1.2, 11.7, 1.2, 11.7, 8.6, 15.0, 8.6, 10, 15.2, 5.0, 8.6, 8.3, 8.6 },       -- 向下箭头（杆 + 三角头）
        { 2, 13.0, 5.2, 13.0, 5.2, 16.5, 14.8, 16.5, 14.8, 13.0, 18, 13.0, 18, 19.4, 2, 19.4 }, -- 托盘（U 形）
    },
}

-- 左→右：与 Pr 源监视器底部栏一致（Pr 里"插入/覆盖/切换代理"在 mpv 无意义，不画也不留位）
local PRBAR_BTN = {
    -- 打标记两侧各放一个"跳标记"（Pr 的按钮栏里没有，是给鼠标党的补充；三件事聚在最左端）
    { name = 'prev-marker', icon = 'marker_prev', label = '上一个标记' },
    { name = 'add',         icon = 'marker',      label = '打标记' },
    { name = 'next-marker', icon = 'marker_next', label = '下一个标记' },
    { name = 'in-set',      icon = 'brace_in',    label = '标记入点' },
    { name = 'out-set',  icon = 'brace_out', label = '标记出点' },
    { name = 'goto-in',  icon = 'goto_in',   label = '转到入点', need = 'in' },
    { name = 'back1',    icon = 'back1',     label = '后退一帧' },
    { name = 'play',     icon = 'play',      label = '播放 / 暂停' },
    { name = 'fwd1',     icon = 'fwd1',      label = '向前一帧' },
    { name = 'goto-out', icon = 'goto_out',  label = '转到出点', need = 'out' },
    { name = 'shot',     icon = 'camera',    label = '截取当前帧' },
}

-- ASS 填充多边形：pts 可以是 {x1,y1, x2,y2, ...}（单条闭合多边形），
-- 也可以是 {{...},{...}}（多条子路径：内圈反向走，靠 nonzero 填充规则挖空 —— 镜头环这类"带孔"图标用）
local function poly_line(x, y, s, color, alpha, pts)
    local function path_of(list)
        local t = {}
        for i = 1, #list, 2 do
            t[#t + 1] = string.format('%.1f %.1f', list[i] * s, (list[i + 1] or 0) * s)
        end
        t[#t + 1] = string.format('%.1f %.1f', list[1] * s, list[2] * s)     -- 闭合路径
        return 'm ' .. table.concat(t, ' l ')
    end
    local parts = {}
    if type(pts[1]) == 'table' then
        for _, sub in ipairs(pts) do parts[#parts + 1] = path_of(sub) end
    else
        parts[#parts + 1] = path_of(pts)
    end
    return string.format('{\\an7\\pos(%d,%d)\\p1\\bord0\\shad0\\1c%s\\alpha&H%s&}%s{\\p0}',
        x, y, color or '&HA8A8A8&', alpha or '00', table.concat(parts, ' '))
end

-- ASS 圆角矩形：四角用三次贝塞尔（k=0.5523 是标准圆近似系数）
local function round_rect_line(x, y, w, h, r, rgb, alpha)
    if r > w / 2 then r = math.floor(w / 2) end
    if r > h / 2 then r = math.floor(h / 2) end
    local k = r * 0.5523
    local p = string.format(
        'm %.1f 0 l %.1f 0 b %.1f 0 %.1f %.1f %.1f %.1f l %.1f %.1f'
        .. ' b %.1f %.1f %.1f %.1f %.1f %.1f l %.1f %.1f'
        .. ' b %.1f %.1f %.1f %.1f %.1f %.1f l %.1f %.1f b %.1f %.1f %.1f 0 %.1f 0',
        r, w - r,
        w - r + k, w, r - k, w, r,
        w, h - r,
        w, h - r + k, w - r + k, h, w - r, h,
        r, h,
        r - k, h, 0, h - r + k, 0, h - r,
        0, r,
        0, r - k, r - k, r)
    return string.format('{\\an7\\pos(%d,%d)\\p1\\bord0\\shad0\\1c%s\\alpha&H%s&}%s{\\p0}',
        x, y, rgb or '&H2B2B2B&', alpha or '28', p)
end

-- P41（2027-01-02）：面板代码在这几样之前声明 → 先挂到 UI 表上（面板运行时才取，晚绑定）
UI.poly_line = poly_line
UI.round_rect_line = round_rect_line
UI.icons = ICONS

local function prbar_metrics()
    local w, h = osd_size()
    -- 上限 1.5 是为 1080p 定的；1600p@1.75 下 h/1080 = 1.481 还差 1.3% 就顶到，
    -- 再高的屏（4K/2x）会被硬截住导致控件偏小。抬到 2.0 只留余量，当前分辨率观感不变（P7）。
    local scale = math.max(0.8, math.min(2.0, h / 1080)) * (tonumber(o.bar_scale) or 1.0)
    local icon = math.max(10, math.floor(22 * scale + 0.5))
    local pad = math.max(4, math.floor(9 * scale + 0.5))
    local gap = math.max(2, math.floor(4 * scale + 0.5))
    local bpad = math.max(4, math.floor(7 * scale + 0.5))
    local cell = icon + 2 * pad
    local bar_w = #PRBAR_BTN * cell + (#PRBAR_BTN - 1) * gap + 2 * bpad
    local bar_h = cell + 2 * bpad
    local x = math.max(8, math.floor((w - bar_w) / 2))
    local y = math.max(8, h - bar_h - math.floor(24 * scale + 0.5))
    return { w = w, h = h, scale = scale, icon = icon, pad = pad, cell = cell, gap = gap,
             bpad = bpad, bar_w = bar_w, bar_h = bar_h, x = x, y = y }
end

-- 控制栏按钮的鼠标区域：重绘时先全部关掉，再按需打开（置灰的按钮不注册）
local BAR_SECTIONS = {}
local PRBAR_BOX_SIG = nil          -- 命中框的指纹：只在变化时打日志（给自动化测试算坐标用）
local function bar_sections_off()
    for _, sec in pairs(BAR_SECTIONS) do
        mp.commandv('disable-section', sec)
        mp.set_mouse_area(0, 0, 0, 0, sec)
    end
end

local function render_prbar()
    local m = prbar_metrics()
    bar_sections_off()
    if UI_INPUT_HIDDEN or not (UI.bar and UI.style == 'prbar') then
        PRBAR_BUTTONS = {}
        set_overlay(overlay_bar, nil, m.w, m.h)
        return
    end
    local paused = mp.get_property_native('pause') and true or false
    local lines = { round_rect_line(m.x, m.y, m.bar_w, m.bar_h,
        math.floor(m.cell * 0.28), '&H2B2B2B&', '28') }
    local buttons = {}
    for i, b in ipairs(PRBAR_BTN) do
        local bx = m.x + m.bpad + (i - 1) * (m.cell + m.gap)
        local by = m.y + m.bpad
        local hovered = (UI.hover == ('bar:' .. b.name))
        local disabled = (b.need == 'in' and not IN_FRAME) or (b.need == 'out' and not OUT_FRAME)
            or ((b.name == 'add' or b.name == 'in-set' or b.name == 'out-set') and not UI.can_write())   -- P39：只读下置灰
        if hovered and not disabled then
            lines[#lines + 1] = round_rect_line(bx, by, m.cell, m.cell,
                math.floor(m.cell * 0.22), '&H3C6E9E&', '40')
        end
        local fg = disabled and '&H5A5A5A&' or (hovered and '&HFFFFFF&' or '&HA8A8A8&')
        local key = b.icon
        if b.name == 'play' and not paused then key = 'pause' end   -- 正在播放 → 显示"暂停"图标
        for _, poly in ipairs(ICONS[key] or {}) do
            lines[#lines + 1] = poly_line(bx + m.pad, by + m.pad, m.icon / 20, fg, '00', poly)
        end
        buttons[#buttons + 1] = { name = 'bar:' .. b.name, act = b.name, label = b.label,
                                  x = bx, y = by, w = m.cell, h = m.cell, disabled = disabled }
    end
    -- 悬停提示（默认关：o.bar_tooltip=false）：在按钮上方画一个自适应宽度的小框。
    -- 贴左/贴右的按钮要把框往里挪，否则会顶出屏幕。
    if o.bar_tooltip and UI.hover then
        for _, b in ipairs(buttons) do
            if b.name == UI.hover then
                local tsize = math.max(13, math.floor(m.cell * 0.5))
                local tw = math.floor(visual_width(b.label) * tsize * 0.58) + 14
                local th = tsize + 10
                local tx = math.floor(b.x + b.w / 2 - tw / 2)
                if tx < 6 then tx = 6 end
                if tx + tw > m.w - 6 then tx = m.w - 6 - tw end
                local ty = m.y - th - 6
                if ty < 6 then ty = m.y + m.bar_h + 6 end       -- 栏贴着屏幕顶时改画到下方
                lines[#lines + 1] = round_rect_line(tx, ty, tw, th, 4, '&H141414&', '12')
                lines[#lines + 1] = text_line(tx + 7, ty + 5, tsize, '&HFFFFFF&', b.label)
                break
            end
        end
    end
    set_overlay(overlay_bar, lines, m.w, m.h)
    PRBAR_BUTTONS = buttons

    -- 注册鼠标区域：与旧面板同一套机制（每个按钮一个 section，mbtn_left → script-binding）。
    -- 置灰的按钮**不注册**（点了不该有反应）；section 名字记住，下次重绘好统一关掉。
    for _, b in ipairs(buttons) do
        if not b.disabled then
            local id = 'bar-' .. b.act
            b.section = 'sm_' .. id:gsub('%-', '_')
            BAR_SECTIONS[b.act] = b.section
            mp.commandv('define-section', b.section,
                'mbtn_left script-binding ' .. BIND_PREFIX .. id, 'force')
            mp.commandv('enable-section', b.section)
            mp.set_mouse_area(b.x, b.y, b.x + b.w, b.y + b.h, b.section)
        end
    end

    -- 命中框只在"变了"时打进日志（窗口缩放 / 换样式 / 出入点被设或清）：自动化测试靠它算点击坐标
    local sig = {}
    for _, b in ipairs(buttons) do
        sig[#sig + 1] = string.format('%s=%d,%d,%d,%d%s', b.act, b.x, b.y, b.w, b.h,
            b.disabled and ',off' or '')
    end
    local s = table.concat(sig, ' ')
    if s ~= PRBAR_BOX_SIG then
        PRBAR_BOX_SIG = s
        msg.verbose(string.format('控制栏按钮框：osd=%dx%d %s', m.w, m.h, s))
    end
end

----------------------------------------------------------------------
-- 第 9 条：可缩放时间轴（Pr 源监视器风格）—— r45 静态版
----------------------------------------------------------------------
-- 状态：nil = 整片；r46 的缩放/平移只改这两个值（渲染永远从它们出发）
-- cur_file / saved 用来"只记住同一个文件的范围"（换文件不继承别人的窗口）
local TL = { t0 = nil, t1 = nil, cur_file = nil, saved = nil }

-- 当前文件的"键"（只用文件名：同一文件在不同入口写法可能不同，basename 更稳）
TL.file_key = function()
    local p = mp.get_property('path') or ''
    return (p:match('[^\\/]*$') or p)
end

local function tl_span()
    local dur = mp.get_property_number('duration')
    if not dur or dur <= 0 then return nil end
    -- 第 9 条 r46：换文件时只把"这个文件上次的范围"接回来；别的文件的范围不继承
    local path = TL.file_key()
    if path ~= TL.cur_file then
        TL.cur_file = path
        local saved = TL.saved
        TL.saved = nil
        if saved and saved.file == path then
            TL.t0, TL.t1 = saved.t0, saved.t1
        else
            TL.t0, TL.t1 = nil, nil
        end
    end
    local t0 = TL.t0 or 0
    local t1 = TL.t1 or dur
    if t0 < 0 then t0 = 0 end
    if t1 > dur then t1 = dur end
    if t1 - t0 < 1e-6 then t0, t1 = 0, dur end
    return t0, t1, dur
end

local function tl_metrics()
    local w, h = osd_size()
    local bm = prbar_metrics()                    -- 与控制栏同一套缩放；位置贴着控制栏正上方
    local s = bm.scale * (tonumber(o.tl_scale) or 1.0)   -- 时间轴自己的缩放因子（与控制栏解耦，用户可自己找比例）
    -- 比例尺要大一些（原来 62% 显得比下面控制栏"内容多、格子挤"）
    local width = math.min(math.floor(w * 0.84), w - 60)
    if width < 280 then width = math.max(200, w - 40) end
    -- 每行高度只在这里算一次；render_timeline 按同一套数字排位置，总高也由它们累加，
    -- 这样"最底下那条横线"永远真的落在它该在的地方（刻度基线 / 概览条在最底部）
    local pad     = math.max(5, math.floor(6 * s + 0.5))
    local tc_sz   = math.max(10, math.floor(11 * s + 0.5))
    -- 圆的**视觉**半径：poly 半径 cr + 1（外圈）+ 1（描边）＝ cr+2。
    -- Pr 的构造是"轨道高度 = 圆的直径、圆与轨道上下沿相切"，概览行必须容得下整个圆，
    -- 所以 ov_h 和轨道高都按视觉半径算（以前按 7*s 算，圆比轨道高一半，超出轨道的部分点不到）。
    -- 视觉半径 = poly 半径 + 1（外圈）；轨道高 = 2*crv 才能和圆上下沿正好齐平
    -- （早先按 +2 算，轨道比圆高出各 1 px —— 用户看到的"条上下多露出 1px"）
    -- r57：环径改由**环心距**派生，不再跟 s 走。
    -- s = bm.scale * tl_scale，只随窗口物理高变化；环心距只随 display-hidpi-scale 变化。
    -- 两条不同源的曲线相减才是横轴（两环之间那段），于是「高分辨率 + 100% DPI」下会算成负数
    -- （2560x1600@100% -> -2 px，3840x2160@100% -> -8 px）：两环叠死，横轴既点不中也拖不动。
    -- Pr 的比例是 22 逻辑环心距 / 10 逻辑环径 => 取 45%，横轴恒约 12 逻辑 px。见 测量总账 §7.8。
    local ring_d  = math.max(6, math.floor((TL.ov_min_px and TL.ov_min_px() or 22) * 0.45 + 0.5))
    local crv     = math.max(3, math.floor(ring_d / 2 + 0.5))
    local ov_h    = math.max(6, math.floor(7 * s + 0.5), 2 * crv + 2)
    local lab_sz  = math.max(9, tc_sz - 2)
    local mh      = math.max(5, math.floor(7 * s + 0.5))
    local tick_h  = math.max(3, math.floor(5 * s + 0.5))
    local tick_h2 = math.max(6, math.floor(8 * s + 0.5))
    local gap     = math.max(1, math.floor(2 * s + 0.5))
    -- 用户 2027-01-01：标记往上移、与刻度数字相切（留 1–2 px），下面让出更多空间给播放头
    -- 标签字形底边实际在 row_lab+lab_sz−4（字号 16 的字形约 13 高）⇒ 行距取负 2 px 才让「字形底 → 标记顶」可见间隙 1 px（用户：1–2 px 相切）
    local gap_mk  = -math.max(1, math.floor(gap * 0.4 + 0.5))   -- −1 px ⇒ 字形底到标记顶可见间隙 2 px（实测 0px 太贴、4px 太远）
    -- 刻度带高度（band_h，含标记竖条的长度）；tick_h2 仍是「大刻度线的长度」
    local band_h  = math.max(tick_h2, math.floor(11 * s + 0.5))
    local height  = pad + tc_sz + gap + lab_sz + gap_mk + mh + band_h + gap + ov_h + pad
    local x = math.max(8, math.floor((w - width) / 2))
    local y = math.max(8, bm.y - height - math.floor(6 * s + 0.5))
    return { w = w, h = h, scale = s, x = x, y = y, width = width, height = height,
             pad = pad, tc_sz = tc_sz, ov_h = ov_h, cr = crv, lab_sz = lab_sz, mh = mh,
             tick_h = tick_h, tick_h2 = tick_h2, gap = gap, gap_mk = gap_mk, band_h = band_h,
             mw = math.max(5, math.floor(6 * s + 0.5)),                     -- 播放头头型宽
             mw_mk = math.max(4, math.floor(5 * s + 0.5)) }                 -- 标记头型宽（Pr 里标记比播放头瘦一点）
end

local function render_timeline()
    local m = tl_metrics()
    local t0, t1, dur = tl_span()
    if UI_INPUT_HIDDEN or not (UI.bar and UI.style == 'prbar' and o.tl) or not t0 then
        set_overlay(overlay_tl, nil, m.w, m.h)
        if TL.place then TL.place(nil) end          -- 隐藏时把可点区域一并清掉
        return
    end
    local s = m.scale
    local fps = get_fps() or 25
    local pad = m.pad
    local x0 = m.x + pad
    local x1 = m.x + m.width - pad
    local rw = x1 - x0
    TL.rw = rw                                   -- 概览条幂律的指数要靠它（TL.bar_pow）
    local span = t1 - t0
    local lines = { round_rect_line(m.x, m.y, m.width, m.height, math.floor(8 * s + 0.5), '&H1E1E1E&', '18') }

    -- 行位置全部由 tl_metrics 的同一套高度推出来（那里算总高，这里排位置，不许各写一份）
    -- 从上往下：两端时间码 → 刻度标签 → 标记头型 → 刻度尺（基线）→ 概览 ⚪==⚪（Pr 的位置：块的最底部）
    local tc_sz, ov_h, lab_sz = m.tc_sz, m.ov_h, m.lab_sz
    local mh, tick_h, tick_h2, gap = m.mh, m.tick_h, m.tick_h2, m.gap
    local gap_mk, band_h = m.gap_mk, m.band_h
    local mw, mw_mk = m.mw, m.mw_mk
    local cy = m.y + pad
    local row_tc = cy
    cy = cy + tc_sz + gap
    local row_lab = cy
    cy = cy + lab_sz + gap_mk                  -- 用户 2027-01-01：标记与刻度数字只隔 1–2 px（相切），把空间让给下面
    local row_mk = cy
    local rl_y = row_mk + mh + band_h - 1      -- 刻度基线：竖条、头型尖端、刻度都落在它上面
    local row_ov = rl_y + 1 + gap              -- 概览条在基线**下面**（Pr 是这么放的）
    local ph = mh + tick_h2                    -- 播放头头型高度：顶到标记那一行，尖端正好落在基线上

    -- Pr 的"盾形"头型（上宽下窄、尖端在底部中间）；(x,y) = 左上角
    local function shield_pts(h, wd)
        local yv = math.floor(0.62 * h * 20 / wd + 0.5)
        local yt = math.floor(h * 20 / wd + 0.5)
        return { 0, 0, 20, 0, 20, yv, 10, yt, 0, yv }
    end

    local function t2x(t)
        local x = x0 + (t - t0) / span * rw
        if x < x0 then x = x0 end
        if x > x1 then x = x1 end
        return x
    end
    local function ov2x(t) return x0 + t / dur * rw end

    -- ① 时间码行（P36）：左 = 可见范围起点 · 中 = 播放头时间戳（固定中点，独立样式 = Pr 蓝字）· 右 = 可见范围终点
    --    中点 / 右端 的 x 各带一个偏移（script-opts: tl_tc_mid_dx / tl_tc_right_dx，默认 0；滑块 tools\时间码调参.ps1 现场推）
    local mid_dx   = math.floor(tonumber(o.tl_tc_mid_dx) or 0)
    local right_dx = math.floor(tonumber(o.tl_tc_right_dx) or 0)
    local ltxt = to_timecode(t0, fps)
    local rtxt = to_timecode(t1, fps)
    local wl = math.floor(visual_width(ltxt) * tc_sz * 0.55)
    local wr = math.floor(visual_width(rtxt) * tc_sz * 0.55)
    local xr = x1 - wr + right_dx
    lines[#lines + 1] = text_line(x0, row_tc, tc_sz, '&HB8C4D0&', ltxt)
    lines[#lines + 1] = text_line(xr, row_tc, tc_sz, '&HB8C4D0&', rtxt)
    -- P36 样式：中点时间戳单独一色 —— Pr 时间码蓝 &HEB8C2D&（RGB 45,140,235，采自 reference\Pr源监视器.png 左下时间码）
    --      位置固定在中点（不随播放头移动，只换文字）；与两端撞上就不画（极窄窗口）并令 c_shown=false ⇒ 中点无 goto 命中区
    local ctxt = to_timecode(head_time() or 0, fps)
    local wc = math.floor(visual_width(ctxt) * tc_sz * 0.55)
    local cx_c = x0 + math.floor((rw - wc) / 2) + mid_dx
    local c_shown = (cx_c >= x0 + wl + 6) and (cx_c + wc <= xr - 6)
    if c_shown then
        -- 2027-01-01（用户 m23501/m23588 定稿）：中点＝“粗体蓝字”观感 —— 用 \b1 粗体 + \bord0 无描边 + 纯蓝 &HEB8C2D&。
        --   为什么不靠同色描边加粗：libass 描边基本按整数渲染 —— bord0.5 与 bord0 无差（蓝像素 261≈241），
        --   bord1 偏糊（721），bord2 同色直接糊成实心块（1141）⇒ 改走 \b1 粗体（蓝像素 404，清晰且粗一档）。
        --   两端仍原样：&HB8C4D0& 灰字 + \bord2 黑描边。
        lines[#lines + 1] = text_line(cx_c, row_tc, tc_sz, '&HEB8C2D&', ctxt, true, '&HEB8C2D&', 0)
    end

    -- ② 概览 ⚪==⚪（在刻度基线**下面**）：深色轨道 = 整片可滑动范围，亮段 = 当前可见范围，两端各一个圆
    --    tl_ov_map=sqrt 用 Pr 那种压缩映射（亮段比真实比例长 = 极小区间也抓得住，代价是"看到的长度"不真实）
    local ov_mid = row_ov + math.floor(ov_h / 2)
    -- Pr 的构造：轨道高度 = 圆的直径（圆与轨道上下沿相切），亮段是与轨道同高的矩形
    local crv = m.cr or (math.max(3, math.floor(3.6 * s + 0.5)) + 2)
    local ov_track_h = math.max(3, 2 * crv)
    -- Pr 的构造（用户 16x 截图）：**胶囊轮廓** —— 上下各 1 px 亮线 + 两端半圆，内部再填深色。
    -- 做法：先铺一整块"亮线色"的胶囊，再盖一层内缩 1 px 的轨道色胶囊，留下的就是那 1 px 轮廓。
    -- 环在端点时半径与胶囊圆头相同，正好把半圆盖住（Pr 的效果）。
    -- P9：槽要**兜住环的外沿**（Pr 实测「槽长 == 最大外沿距」）。环心行程仍是 x0..x0+rw，
    -- 环的视觉半径就是 crv（poly 半径 cr+1 = crv），所以两端各外扩 crv 正好让环外沿落在槽沿上。
    -- 再夹 pad-1：小窗口下 pad 只比 crv 大 1~2 px，不夹的话槽会贴死面板边缘（看不到块的左框）。
    -- r56 补：用户 2026-11-07「槽正好包住环外沿的一点，应该再向外扩 1~2 px，让包裹感更明显」
    -- ⇒ 外扩量取 crv + 2，再用 pad - 1 夹住（不能贴死面板边缘，否则块的左框会被吃掉）。
    -- 800p 下 pad = 7 ⇒ 夹到 6，比环外沿多 1 px；1600p 下 pad 更大，可以拿到完整的 +2。
    local ov_ext = math.max(2, math.min(crv + 2, pad - 1))
    local ov_r = math.max(2, math.floor(ov_track_h / 2))
    lines[#lines + 1] = round_rect_line(x0 - ov_ext, ov_mid - ov_r, rw + 2 * ov_ext, ov_track_h, ov_r, '&H313131&', '00')
    local ov_ih = math.max(2, ov_track_h - 2)                 -- 内层高
    local ov_iy = ov_mid - ov_r + 1                          -- 内层顶
    lines[#lines + 1] = round_rect_line(x0 - ov_ext + 1, ov_iy, rw + 2 * ov_ext - 2, ov_ih, math.max(1, ov_r - 1), '&H141414&', '00')
    local function ov_frac(f)
        f = math.max(0, math.min(1, f))
        local mode = o.tl_ov_map or 'linear'
        if mode == 'sqrt' then return math.sqrt(f) end
        if mode == 'pow' then return f ^ (tonumber(o.tl_ov_pow) or 1.29) end   -- Pr 实测：亮段宽 ∝ 区间^1.29
        return f
    end
    local wx0, wx1
    if (o.tl_ov_map or 'linear') == 'bar' and TL.bar_geom then
        local bl, br = TL.bar_geom(t0, t1, dur)     -- Pr 实测形态：宽度只看区间大小，中心线性放大
        wx0, wx1 = x0 + bl * rw, x0 + br * rw
    else
        wx0 = x0 + ov_frac(t0 / dur) * rw
        wx1 = x0 + ov_frac(t1 / dur) * rw
    end
    local cr = math.max(3, math.floor(3.6 * s + 0.5))
    -- r47：极小跨度下亮段会缩到 0 px（1 h 素材缩到 40 f 时真实宽度 ≈ 0.0003 px，整段看不见），
    -- 这里只做**视觉下限**：撑到"两环刚好相切"（2*cr+2，与 Pr 实测的 22 px 下限同口径）。
    -- 反解（bar_solve / bar_solve_px）与命中仍用真实 bar_geom 的结果，所以拖动精度不受影响。
    -- 撑开的目标就是**环心距**（TL.ov_min_px，照 Pr 的 22 逻辑 px 按 dpi 放大）。
    -- 别再加 2*cr+2：下面的 wx0/wx1 是"环心位置"不是"亮段外沿"，
    -- 加了环径会让环心距凭空多一个环宽，反解那边（wmin 只归一化环心距）就跟不上了（P4）。
    local ov_min_px = TL.ov_min_px()
    if wx1 - wx0 < ov_min_px then
        local mid = (wx0 + wx1) / 2
        wx0, wx1 = mid - ov_min_px / 2, mid + ov_min_px / 2
        if wx0 < x0 then wx0, wx1 = x0, x0 + ov_min_px end
        if wx1 > x0 + rw then wx0, wx1 = x0 + rw - ov_min_px, x0 + rw end
    end
    local grk = (TL.grab and TL.grab.kind) or ''      -- 抓取中：对应抓手画亮（r46）
    -- 亮段也画成胶囊：贴到端点时才不会用直角把圆头削掉；两端最终被环盖住（与 Pr 一致）
    -- r56 补三：亮段也改成与**槽同高**（ov_track_h），两端圆头的圆心正好落在环心上（各外延 ov_r）。
    -- 这样环（环径 = 槽高）完全落在亮段内部，环与亮段之间不存在任何不同色的边界 ——
    -- 之前亮段只有内层高（比环矮 2 px），环上下各露出 1~2 px 压在槽底色上，
    -- 16 倍放大后就是用户说的"四个角约 3 px 发黑"（垫圆把暗边从 5 px 压到 3 px，但压不到 0）。
    -- Pr 的可见范围亮段本来就是与轨道同高的，环整个骑在亮段上。
    local seg_x = math.floor(wx0) - ov_r
    local seg_w = math.max(2 * ov_r, math.floor(wx1) - math.floor(wx0) + 2 * ov_r)
    local seg_col = (grk == 'mid') and '&H8A8A8A&' or '&H313131&'
    lines[#lines + 1] = round_rect_line(seg_x, ov_mid - ov_r, seg_w, ov_track_h, ov_r,
        seg_col, '00')
    for i, xc in ipairs({ wx0, wx1 }) do
        local hot = (grk == ((i == 1) and 'left' or 'right'))
        local cx = math.floor(xc)
        -- r56 修：环径恒 = 轨道高 crv，抓取时**不再放大**。
        -- 原来写 r = cr+1（抓取 cr+3），而内层高 = 2*crv-2 = 2*cr+2 ⇒ 非激活时环径 2*cr+2 与内层**正好相切**，
        -- 四个肩角必然留月牙（用户说的"四个角约 5 px 发黑、像凹"）；抓取时 r = cr+3 更把环顶出内层 2 px，
        -- 接缝最大 ⇒ 这就是"只有激活时明显"的成因。
        -- 环径取 crv 后：非激活时环比内层高 2 px（顶出 1 px，肩角被环吃掉），
        -- 抓取时尺寸不变、只变纯白（用户 2026-11-07：激活时环心保持不变，只有横轴高亮）。
        local r = crv
        -- r56 补二：环外面再垫一圈**亮段色**的实心圆（半径 r+1）。
        -- 环径 = 轨道高，上下各顶出内层 1 px，这 1 px 落在槽外圈（0x313131）上 ——
        -- 非激活时外圈与亮段同色看不出，**抓取时亮段变 0x8A8A8A 而外圈不变**，
        -- 于是环的上下肩角又露出一条暗边（用户说的"四个角发黑"，只在激活时明显）。
        -- 垫圆把这一圈涂成亮段色，缺口彻底消失；槽已经外扩到 crv+2，贴端点时垫圆也在槽内。
        -- r56 补四：环壁与亮段**同色时整层不画**。
        -- 抓中间时 ring_col == seg_col（都是 0x8A8A8A），画上去看不见，却会在圆的外沿
        -- 多叠一层抗锯齿 —— 四次 alpha 混合之后，45° 方向的四个斜角最糊（每行只盖住 0.7 px，
        -- 抗锯齿成分最大）。跳过同色层后画面只剩「亮段 + 环心」，斜角干净。
        local ring_col = hot and '&HFFFFFF&' or '&H8A8A8A&'
        if ring_col ~= seg_col then
            lines[#lines + 1] = poly_line(cx - r - 1, ov_mid - r - 1, (r + 1) / 10, seg_col, '00',
                circle_pts(10, 10, 10, false, 48))
            -- Pr 的抓手只有**两层**（16 倍放大截图逐像素量）：亮环 + 中心挖空的暗圆，
            -- 外面没有描边/发光那一圈（以前多画了一层 0x101010 外发光，放大看是"三层"）。
            -- 抓取/hover 时只把环变纯白，尺寸不变（r56 起）。
            lines[#lines + 1] = poly_line(cx - r, ov_mid - r, r / 10, ring_col, '00',
                circle_pts(10, 10, 10, false, 48))
        end
        -- 环厚：Pr 的"亮环 : 暗心"略大于 4:6 ⇒ 两边加起来约 5~6 px（直径 14 px 时 = 单边 3）。
        -- 用户反馈"亮度差大、放大看轮廓发毛" —— 处理方式是**加密多边形**（48 段，见上面的 circle_pts），
        -- 而不是加厚：再厚就变实心圆盘，暗心只剩 5 px，反而不像 Pr 的细环。
        local ring = math.max(2, math.floor(cr * 0.42 + 0.5))
        local rr = r - ring
        -- r55/r56：环心填**非激活的亮段色** 0x313131，不跟随 grk。
        -- 用户 2026-11-07："非激活时环心与横轴同色"（此刻横轴就是 0x313131，两者一致），
        -- "激活时环心保持不变，只有横轴高亮"（横轴变 0x8A8A8A，环心仍是 0x313131）。
        -- 原来固定 0x1D1D1D 比横轴暗一截，非激活时像横轴上被挖了两个洞。
        -- 环心始终被环壁包住（rr < r），贴端点时也不会有一块亮色漏到槽上（1000×700 实测确认）。
        if rr >= 1 then
            lines[#lines + 1] = poly_line(cx - rr, ov_mid - rr, rr / 10, '&H313131&', '00',
                circle_pts(10, 10, 10, false, 48))
        end
    end

    -- ⑥a 播放头竖条：**先画**，下面的刻度会盖在它上面（Pr 的行为：刻度在播放头上层）
    --     放大到"一帧 ≥6px"以后，播放头**吸到帧头**（与 ⑥ 的"当前显示帧"扁条同一个条件）——
    --     到这个倍率，播放头只该落在帧头/刻度上，不该落在帧中间（用户反馈）。
    local t = head_time()
    local PL = '&HFFA64D&'
    local frame_px = (1 / fps) / span * rw          -- 一格帧有多宽
    local fi, pl_t, cx_pl                           -- fi = 当前显示帧号（只在吸帧时算）；pl_t = 实际用来画播放头的时间
    local snap_on = (frame_px >= 6)                 -- P39 修：吸帧判定给标记绘制共用（不依赖 t，没播放头时标记也要吸帧）
    if t and snap_on then
        fi = math.floor(t * fps + 1e-6)
        pl_t = fi / fps
    end
    if t and t >= t0 and t <= t1 then
        local xpl = math.max(x0, math.min(x1, t2x(pl_t or t)))
        cx_pl = math.floor(xpl) + 0.5               -- 1px 竖线画在 [cx,cx+1)，中心是 cx+0.5
        -- P37（2027-01-01）Pr 实测：Pr 的播放头只有盾形（坐在刻度带里），**没有**贯穿竖线 ⇒ 不再画 ⑥a 的竖线
    end

    -- ③ 刻度尺：步长只走"典型值"（半固定 —— 缩放时换档，格子形态不变）
    --   1s 以上：时钟值（1/2/5/10/15/30 秒 → 分 → 1 小时封顶），每条大刻度**恒定 5 段**（4 条小刻度）
    --   1s 以下：回到帧，大刻度 = fps 的整数因子且 ≥2 帧，小刻度份数取能整除的 {5,4,3,2}
    lines[#lines + 1] = rect_line(x0, rl_y, rw, 1, '&H5A5A5A&', '0')
    local fps_i = math.max(1, math.floor(fps + 0.5))
    local function minor_parts(frames)
        for _, k in ipairs({ 5, 4, 3, 2 }) do
            if frames % k == 0 and frames / k >= 1 then return k end
        end
        return 0
    end
    local ladder = {}                       -- {步长(秒), 小刻度份数}，**按步长从小到大**排（选档依赖这个顺序）
    for f = 2, fps_i do
        if fps_i % f == 0 then ladder[#ladder + 1] = { f / fps, minor_parts(f) } end
    end
    for _, v in ipairs({ 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600 }) do
        ladder[#ladder + 1] = { v, 5 }
    end
    -- 一屏大刻度控制在 4~8 条：**从大往小**找第一个"间距 ≤ 上限"的档（上限同时保证标签放得下、不糊在一起）
    local sample_w = math.floor(visual_width('00:00') * lab_sz * 0.55)
    local hi_px = math.max(sample_w + math.floor(10 * s + 0.5), math.floor(rw / 4 + 0.5))
    local step, parts = ladder[1][1], ladder[1][2]      -- 兜底 = 最细的一档（放到一帧一格时不会再粗）
    for k = #ladder, 1, -1 do
        local e = ladder[k]
        if e[1] / span * rw <= hi_px + 0.5 then step, parts = e[1], e[2]; break end
    end
    -- 标签：1s 以上 MM:SS / H:MM:SS；1s 以下 SS:FF（可见范围跨分钟时 MM:SS:FF，跟 Pr 的帧号习惯一致）
    -- 1s 以下按**步长序号**算"名义帧"：fps 常带尾巴（这份素材是 30.0005），用 t*fps 会把 6.000s
    -- 那一格标成上一帧（05:28 而不是 06:00）。
    local cross_min = math.floor(t0 / 60) ~= math.floor(t1 / 60)
    local function tl_label(idx, tt, st)
        if st < 1 then
            local fi = math.floor(idx * step * fps + 0.5)
            -- P31（2026-12-27 修）：帧号→(秒,帧) 必须用**真 fps** 拆，不能用取整后的 fps_i（23.976→24）。
            -- 用 24 拆秒，48 分钟会累计偏 ~3 s（60 min 素材 2927 s 那格标成 44:xxf 而不是 47:xxf）；
            -- 两端时间码走 to_timecode（真 fps）⇒ 改后刻度标签与两端同源。30 fps 时 fps_i==fps，结果不变。
            local ts = fi / fps
            local sec = math.floor(ts + 1e-9)
            local ff = math.floor((ts - sec) * fps + 0.5)
            if ff >= fps_i then ff = 0; sec = sec + 1 end
            -- 帧档的标签带一个 f（11:23f）——一眼看出这是"秒:帧"而不是"分:秒"
            if cross_min then return string.format('%02d:%02d:%02df', math.floor(sec / 60), sec % 60, ff) end
            return string.format('%02d:%02df', sec % 60, ff)
        end
        local sec = math.floor(tt + 1e-6)
        local hh = math.floor(sec / 3600)
        local mm = math.floor(sec % 3600 / 60)
        if hh > 0 then return string.format('%d:%02d:%02d', hh, mm, sec % 60) end
        return string.format('%02d:%02d', mm, sec % 60)
    end
    -- 起点对齐到步长整数倍；减 0.01 步是给 fps 尾巴（29.97/30.0005）留的浮点余量 ——
    -- 否则 6.000s 这种"正好在格子上"的点会被算成 90.0014 步、ceiling 成下一格，整条刻度相位偏一帧。
    -- P29（2026-12-27 修）：起点从 ceil 改成 floor —— 从「≤t0 的最后一个整数倍」起算，
    -- 这样 t0 到首个大刻度之间那一段的小刻度也会画（旧写法从 ≥t0 的首个整数倍起算，
    -- 开头那一整段空白没有刻度；30 s 素材 1.033~3.567 实测 [1.033,1.5) 14 帧无刻度）。
    -- 落在可见范围之前的那个大刻度由下面 `if t_cur >= t0 - 1e-12` 跳过（不能用 x>=x0：t2x 会钳 x）。
    local t_cur = math.floor(t0 / step + 1e-9) * step
    local i_cur = math.floor(t_cur / step + 0.5)          -- 步长序号（= t_cur / step 的整数倍）
    local lab_w = math.floor(visual_width(tl_label(i_cur, t_cur, step)) * lab_sz * 0.55)
    local prev_lab = -9999
    local first_lab = ''                                  -- 第一个真画出去的标签（只进日志，用来核对步长/格式）
    while t_cur <= t1 + 1e-9 do
        -- 大刻度永远落在步长的整数倍上（5s 档就是 5s/10s/15s…，不随可见范围漂移）
        local x = math.floor(t2x(t_cur))
        -- 注意：t2x 会把 x 钳到 [x0,x1]（:2677-2678），所以不能用 x>=x0 判断「在不在范围内」——
        -- 要用时间本身：t_cur 在 t0 之前的那个整数倍（floor 多出来的那一格）不画大刻度/标签。
        if t_cur >= t0 - 1e-12 then
            lines[#lines + 1] = rect_line(x, rl_y - tick_h2, 1, tick_h2, '&H6E6E6E&', '0')
            if o.tl_labels then
                -- 标签独占一行；最右端会被夹回框内，压到前一个就干脆不画（宁可少一个数字，不要糊成一片）
                local txt = tl_label(i_cur, t_cur, step)
                local lx = math.min(x + 3, x1 - lab_w)
                if lx >= x0 and lx >= prev_lab + lab_w + math.floor(6 * s + 0.5) then
                    prev_lab = lx
                    if first_lab == '' then first_lab = txt end
                    lines[#lines + 1] = text_line(lx, row_lab, lab_sz, '&H7A8A9A&', txt)
                end
            end
        end
        if parts and parts >= 2 then
            for k = 1, parts - 1 do
                local tx = math.floor(t2x(t_cur + step * k / parts))
                if tx > x0 and tx < x1 then
                    lines[#lines + 1] = rect_line(tx, rl_y - tick_h, 1, tick_h, '&H5A5A5A&', '0')
                end
            end
        end
        t_cur = t_cur + step
        i_cur = i_cur + 1
    end

    -- ④ 标记（彩色盾形头，比播放头**瘦**一点 —— Pr 里两者接近，标记窄一些；同一像素只画一个）
    -- P37（2027-01-01）选中态：点盾形选中一条后 —— 选中者最后画（浮最上层）、它的竖线满不透明（alpha 00），
    -- 其余标记的盾形亮度降一档（RGB×0.70，竖线仍 '70'）：用户 m24293 —— mpv 侧标记是半透明的，0.55 太淡，0.7 才对
    -- （当初从 Pr源监视器.png 采到的「标记比原色暗约 30%」正是这个降档系数）。选中对象若已不在 S.markers 里（删除/换文件）自动作废。
    local sel = UI.tl_sel
    if sel then
        local alive = false
        for _, mm in ipairs(S.markers) do
            if mm == sel then alive = true break end
        end
        if not alive then UI.tl_sel = nil; sel = nil end
    end
    local order = {}
    for _, mk in ipairs(S.markers) do
        if not (sel and mk == sel) then order[#order + 1] = mk end
    end
    if sel then order[#order + 1] = sel end      -- 选中者放最后 ⇒ 盖在别的盾形上
    local last_x = -999
    for _, mk in ipairs(order) do
        if mk.t >= t0 and mk.t <= t1 then
            -- P39 修（用户 2027-01-01 报：标记有时在播放头正上方、有时在楔形正上方）：
            -- 吸帧态（frame_px ≥ 6）下播放头已吸到帧头（= 楔形左端），但标记仍按原始毫秒时间画 ⇒
            -- Pr 导出的毫秒值落在帧中间时，标记就跑到了楔形上方而不是播放头正上方。
            -- 改为：吸帧态下标记也按 frame_of 的那一帧帧头画（与 playhead 的 fi/fps 同一口径）。
            local mk_t = snap_on and (frame_of(mk.t, fps) / fps) or mk.t
            local x = t2x(mk_t)
            local is_sel = (sel ~= nil and mk == sel)
            if is_sel or (x - last_x >= 2) then
                if not is_sel then last_x = x end
                local c = ass_color(mk.color or 0)
                if sel and not is_sel then
                    local rc = COLORS[mk.color or 0] or COLORS[1]
                    c = string.format('&H%02X%02X%02X&',
                        math.floor(rc.rgb[3] * 0.70 + 0.5), math.floor(rc.rgb[2] * 0.70 + 0.5),
                        math.floor(rc.rgb[1] * 0.70 + 0.5))
                end
                -- 中心线取 +0.5：1px 的竖线画在 [cx,cx+1)，中心是 cx+0.5，头型按同一条中心对称
                local cx = math.floor(x) + 0.5
                lines[#lines + 1] = poly_line(cx - mw_mk / 2, rl_y - band_h - mh, mw_mk / 20, c, '00',
                    shield_pts(mh, mw_mk))
                lines[#lines + 1] = rect_line(math.floor(cx), rl_y - band_h, 1, band_h, c,
                    is_sel and '00' or '70')
            end
        end
    end

    -- ⑤ 出入点：区间淡色带 + 两个方括号（区间武装中用另一种色）
    local xi_x, xo_x
    if IN_FRAME or OUT_FRAME then
        local xi = IN_FRAME and t2x(frame_seconds(IN_FRAME)) or nil
        local xo = OUT_FRAME and t2x(frame_seconds(OUT_FRAME)) or nil
        xi_x, xo_x = xi, xo
        local band = RANGE_ARMED and '&H2A6E2A&' or '&H6E4A2A&'
        -- 括号与淡色带从刻度标签那一行一直画到基线（Pr 的出入点括号也是整条高度）
        local bh = rl_y - row_lab + 1
        if xi and xo and xo > xi then
            lines[#lines + 1] = rect_line(math.floor(xi), row_lab, math.max(1, math.floor(xo - xi)), bh, band, '70')
        end
        local bw = math.max(2, math.floor(2 * s + 0.5))
        local arm = math.max(4, math.floor(5 * s + 0.5))
        for _, spec in ipairs({ { xi, 1 }, { xo, -1 } }) do
            local x = spec[1]
            if x then
                local ax = math.floor(x - (spec[2] < 0 and arm or 0))
                lines[#lines + 1] = rect_line(math.floor(x), row_lab, bw, bh, '&HFFFFFF&', '10')
                lines[#lines + 1] = rect_line(ax, row_lab, arm, bw, '&HFFFFFF&', '10')
                lines[#lines + 1] = rect_line(ax, rl_y - bw, arm, bw, '&HFFFFFF&', '10')
            end
        end
    end

    -- ⑥ 播放头头型：Pr 的"盾形"（尖端落在基线上）；放大到一帧 ≥6px 时，把"当前显示帧"那一格
    --    画成蓝色扁条 —— Pr 用它提示"监视器上现在显示的是哪一帧"（扁条在哪边就说明头偏在哪边）。
    --    在范围外 = 对应边缘画方向小箭头（用户定的）。
    if t then
        if t >= t0 and t <= t1 then
            -- 播放头尺寸（Pr 宽:高 = 19:21）
            -- 用户 2027-01-01 第一次：放大（8×9 → 12×13）；第二次：只调 x 宽度（y 高度不动）⇒ 宽 = 1.375× 标记宽 = 11、高仍 13（按 1.5× 标记宽 × 21/19 得）
            local mw_pl = math.max(6, math.floor(mw_mk * 1.375 + 0.5))
            local ph_pl = math.max(4, math.floor(mw_mk * 1.5 * (21 / 19) + 0.5))
            if fi then                                     -- 一帧 ≥6px：画出"当前显示帧"那一格
                -- 用户 2027-01-01：Pr 的这条横条很细 —— 只在盾形**下斜脚的下半段**（斜脚中点 → 尖端）那一小段高度，
                -- 且**右下角是钝角的楔形**（右端上宽下窄，斜切进去）。旧版 bh = tick_h2/2 几乎和播放头一样高。
                local taper = ph_pl - math.floor(0.62 * ph_pl + 0.5)      -- 盾形下斜脚高度（0.38×h）
                local bh = math.max(2, math.floor(taper / 2 + 0.5))       -- 下斜脚的一半高（Pr: 5/21 ≈ 0.24 盾高 → 13×0.24 ≈ 3）
                local bw = math.max(2, math.floor(frame_px))
                local bx = math.floor(t2x(fi / fps))
                local slant = math.max(1, math.floor(bh * 0.6 + 0.5))     -- 右下角斜切量（楔形）
                lines[#lines + 1] = poly_line(bx, rl_y - bh, 1, PL, '00',
                    { 0, 0, bw, 0, bw - slant, bh, 0, bh })
            end
            -- P37（2027-01-01）Pr 实测口径：播放头 = 盾形坐在刻度带里（尖端落在刻度线），与上方标记盾形不重叠。
            -- 旧版 ph = mh + tick_h2 太高，把标记盾形整条盖住。刻度带已加高到 band_h=18 ⇒ 13 高播放头顶 = rl_y−13 = 777，
            -- 标记尖 = rl_y−band_h = 772 ⇒ 中间留 5 px 空隙（不顶着）。
            lines[#lines + 1] = poly_line(cx_pl - mw_pl / 2, rl_y - ph_pl, mw_pl / 20, PL, '00',
                shield_pts(ph_pl, mw_pl))
            -- P37 外观调整 4（用户 m24235）：Pr 实测播放头尖端有一条**纯黑 2 px 缺口**（`reference\Frame_zoom.png` 第 41-42 列，
            -- rows 46..50 = 盾形斜脚起点 → 尖端；`Pr源监视器.png` 同）—— 那是刻度线画在播放头**上面**盖出来的。
            -- 我们刻度在 ③ 段已画完（会被播放头盖住）⇒ 这里在播放头之后补画同一条黑缺口（颜色实测 (0,0,0)）。
            -- 缺口宽度按**窗口高度**自适应（用户 m24235：小窗口下固定 2px 显得太粗）
            -- 参考窗高 1080 → 2.4 px：1600×900 → 2 px（`floor(900/1080*2.4+0.5)=2`）；800×450 → 1 px；1440 → 3 px
            -- 上限：不超过播放头宽 −2（免得比盾形还宽）
            local ty = math.floor(0.62 * ph_pl + 0.5)               -- 斜脚起点（相对盾顶）
            local nw = math.max(1, math.floor((m.h or 900) / 1080 * 2.4 + 0.5))
            if nw > mw_pl - 2 then nw = math.max(1, mw_pl - 2) end
            lines[#lines + 1] = rect_line(math.floor(cx_pl - nw / 2), rl_y - ph_pl + ty, nw, ph_pl - ty, '&H000000&', '00')
        elseif t < t0 then
            lines[#lines + 1] = poly_line(x0 + 2, rl_y - ph, ph / 20, PL, '20',
                { 20, 0, 0, 10, 20, 20 })
        else
            lines[#lines + 1] = poly_line(x1 - ph - 2, rl_y - ph, ph / 20, PL, '20',
                { 0, 0, 20, 10, 0, 20 })
        end
    end

    set_overlay(overlay_tl, lines, m.w, m.h)
    -- r46：把这一帧的几何交给鼠标交互（一个 section 覆盖整块，按 y 落在哪一行分派）
    if TL.place then
        TL.place({
            x0 = x0, x1 = x1, rw = rw, t0 = t0, t1 = t1, span = span, dur = dur, fps = fps,
            y_tc = row_tc, h_tc = tc_sz, y_lab = row_lab, rl_y = rl_y,
            y_ov = row_ov, h_ov = ov_h, w_l = wl, w_r = wr, wx0 = wx0, wx1 = wx1, cr = crv,
            ov_mid = ov_mid, ov_r = ov_r,   -- P39 修：概览条（横轴）命中按「轨道/环」的真实上下沿算（不再用整行高）
            snap = (frame_px >= 6),          -- P39 修：吸帧态（一帧 ≥6px）—— 标记也按帧头画/命中，与播放头/楔形同源
            c_x = c_shown and cx_c or nil, c_w = c_shown and wc or nil,   -- P36：中点播放头时间戳（可点 = goto）
            x_r = xr,   -- P36：右端时间码实际画在哪（可调偏移；点它 = 输入可见范围终点）
            mh = mh, tick_h2 = tick_h2, band = band_h, mw_mk = mw_mk, tc_sz = tc_sz,   -- P37：盾形命中 / hover tooltip 用（band = 刻度带高）
        })
    end
    -- 中间量打进日志（位置类问题只能靠它精确定位，别靠肉眼数像素）
    msg.verbose(string.format('时间轴：范围 %.3f~%.3f ｜ 画布 x %d..%d ｜ 行数 %d ｜ 大刻度 %.4fs×%d段 ｜ 标签%s 首标=%s ｜ 入=%s 出=%s ｜ 播放头=%s ｜ 几何 tc=%d,%d 标签行=%d 基线=%d 概览=%d 概览x=%d,%d 码宽=%d/%d 概览k=%.4f 概览p=%.4f 环心距min=%d',
        t0, t1, x0, x1, #lines,
        step, parts or 0, o.tl_labels and 'on' or 'off', first_lab ~= '' and first_lab or '（无）',
        xi_x and string.format('%.0f', xi_x) or '无', xo_x and string.format('%.0f', xo_x) or '无',
        t and string.format('%.3f 吸帧=%s 帧宽=%.1fpx 头x=%.0f', t, fi and tostring(fi) or '关',
            frame_px, cx_pl or -1) or '无',
        row_tc, tc_sz, row_lab, rl_y, row_ov, wx0, wx1, wl, wr,
        (o.tl_ov_map == 'bar' and TL.bar_k) and TL.bar_k(math.max(0, math.min(1, span / math.max(1e-6, dur))), dur) or 1,
        (o.tl_ov_map == 'bar') and TL.bar_pow(dur) or 1, TL.ov_min_px()))
end

----------------------------------------------------------------------
-- 第 9 条 r46：时间轴的缩放 / 平移（滚轮 + 键盘 + 脚本绑定）
----------------------------------------------------------------------
-- 约定（与用户对齐）：
--   · 滚轮以【播放头】为轴缩放；播放头不在可见范围内时以最近的那条边为轴（那条边不动）
--   · 单滚 = 中步长；Ctrl+滚轮 = 细；Shift+滚轮 = 粗
--   · Alt+滚轮 = 左右平移，Shift+Alt+滚轮 = 粗平移；Ctrl+Alt+滚轮 不占用（留给用户/mpv）
--   · 键盘默认 Alt+= / Alt+- / Alt+0（keys.conf 可改）
--   · 最小跨度 = tl_min_frames 帧（r47 起默认 40 帧：Pr 实测缩到最短的可见范围约 43 帧，
--     且与片长无关；tl_min_mode='px' 可切回旧的"按概览条 40 px 反推"口径）
--   · 范围跨重启记住 —— 但只记"同一个文件"的（ui.json 里 tl_file / tl_t0 / tl_t1）
local function tl_init()      -- 整块塞进一个函数：Lua 5.1 主块最多 200 个 local，这个文件已经很挤
-- 步长（用户实测反馈：原来 ×1.5/×1.12/×2.5 整体偏粗，Ctrl 的手感已经像 Pr 的 Shift ⇒ 全部调细）；
-- 可用 tl_zoom_steps = '普通,细,粗' 自己调（重启生效）
local TL_STEP = { plain = 1.10, ctrl = 1.03, shift = 1.35, key = 2.0 }
local TL_PAN  = { plain = 1, shift = 5 }   -- 每格平移的像素数（Pr 实测 2026-12-26：Alt=±1 px、Shift+Alt=±5 px；时域换算见 tl_pan）
-- 概览条最小环心距要按系统 dpi 放大：mpv 的 OSD 坐标是**窗口物理像素**
-- （display-width 报 2560 而屏幕物理宽就是 2560），而 Pr 的 22 px 是**逻辑像素**。
-- display-hidpi-scale 只在有窗口时才有值，用 observe 跟着走（全屏 / 换显示器会变）；
-- 取不到就按 1.0 —— 800p@100% 下 22*1.0 就是 22，与原来 27 的观感基本一致。
do
    local hv = mp.get_property_number('display-hidpi-scale')
    if hv and hv > 0 then TL.hidpi = hv end
    mp.observe_property('display-hidpi-scale', 'number', function(_, n)
        if n and n > 0 then TL.hidpi = n end
    end)
end
do
    local a, b, c = tostring(o.tl_zoom_steps or ''):match('([%d%.]+)%s*,%s*([%d%.]+)%s*,%s*([%d%.]+)')
    if tonumber(a) and tonumber(b) and tonumber(c) then
        TL_STEP.plain, TL_STEP.ctrl, TL_STEP.shift = tonumber(a), tonumber(b), tonumber(c)
    end
    TL_STEP.key = tonumber(o.tl_key_step) or 2.0
end

local function tl_min_span()
    local fr = tonumber(o.tl_min_frames) or 40
    if fr < 1 then fr = 1 end
    local s = fr / (get_fps() or 25)
    -- r47：默认只按帧（与片长无关）。Pr 实测（测量-Pr概览条与最小可见范围.md）：
    --   30 s 素材缩到最短 = 1.447 s 可见范围（43.4 帧）、60 min 素材 = 6.17 s（148 帧）
    --   ⇒ 能缩多细与片长无关；旧做法用概览条 40 px 反推，会得到恒定 8.07% 片长
    --   （1 h → 290 s / 8714 帧），这正是"1 h 素材只能到 5 min"的根因。
    -- tl_min_mode='px' 保留旧口径做对照 / 回退。
    if (o.tl_min_mode or 'frames') == 'px' then
        local g, dur = TL.geo, mp.get_property_number('duration')
        if (o.tl_ov_map or 'linear') == 'bar' and g and g.rw and g.rw > 0 and dur and dur > 0 then
            local pow = tonumber(o.tl_ov_pow) or 1.30
            local u = (tonumber(o.tl_min_px) or 40) / g.rw
            if u > 0 and u < 1 then s = math.max(s, dur * u ^ (1 / pow)) end
        end
    end
    return s
end

-- 夹取：最小跨度 + 不出片头/片尾（full=true 表示等于整片，此时 TL 里存 nil）
local function tl_clamp_range(t0n, t1n, dur)
    local minspan = tl_min_span()
    if minspan > dur then minspan = dur end
    local span = t1n - t0n
    if span < minspan then                       -- 太小 ⇒ 中心不动，放大到最小跨度
        local c = (t0n + t1n) / 2
        t0n, t1n = c - minspan / 2, c + minspan / 2
        span = minspan
    end
    if span >= dur - 1e-9 then return 0, dur, true end
    if t0n < 0 then t0n, t1n = 0, span end
    if t1n > dur then t1n, t0n = dur, dur - span end
    return t0n, t1n, false
end

-- 统一入口：夹取 → 落盘 → 重绘 → 记日志（why 会打进日志，自动化测试靠它认路）
local function tl_set_range(t0n, t1n, why, save)
    local dur = mp.get_property_number('duration')
    if not dur or dur <= 0 then return end
    local t0c, t1c, full = tl_clamp_range(t0n, t1n, dur)
    TL.t0 = full and nil or t0c
    TL.t1 = full and nil or t1c
    if save ~= false and save_ui_state then save_ui_state() end
    log('时间轴%s：范围 %.3f ~ %.3f（跨度 %.3f / 整片 %.3f）',
        why and ('·' .. why) or '设置', t0c, t1c, t1c - t0c, dur)
    render_timeline()
end

local function tl_zoom(factor, why)
    if TL.grab then TL.drop('缩放') end
    local t0c, t1c = tl_span()
    local dur = mp.get_property_number('duration')
    if not t0c or not dur then return end
    local span = t1c - t0c
    local minspan = tl_min_span()
    -- 已经顶在最小跨度上再放大 = 什么都不做。否则会出现"跨度缩不动、整段却在漂"的不对称
    -- （用户实测：在 00:00 按 = 到最小再按 - 时区间整体向右漂，根因之一就在这里）。
    if factor > 1 and span <= minspan + 1e-9 then
        msg.verbose(string.format('时间轴·已在最小跨度 %.3f s，再放大无效', span))
        return
    end
    local anchor = mp.get_property_number('time-pos')
    if not anchor then anchor = (t0c + t1c) / 2 end
    if anchor < t0c then anchor = t0c end              -- 播放头在范围外 ⇒ 以最近的边为轴
    if anchor > t1c then anchor = t1c end
    local p = (anchor - t0c) / span
    -- 锚点模式：head = 死钉播放头；center = 钉区间中心；
    --           pr   = 每档把播放头往中心拉（上一轮按 T3 拟合：偏移 ×2/3）；
    --           snap = 缩放后播放头**直接落在区间正中**（NS1 实测：Pr 从整片缩一档时 p 由 0.3333 → 0.5000）
    local anchor_mode = o.tl_zoom_anchor or 'head'
    if anchor_mode == 'center' then
        anchor = (t0c + t1c) / 2
        p = 0.5
    elseif anchor_mode == 'snap' then
        p = 0.5
    elseif anchor_mode == 'pr' then
        local pull = tonumber(o.tl_zoom_pull) or 0.585
        if pull > 0 then
            p = 0.5 + (p - 0.5) * (1 / factor) ^ pull
            msg.verbose(string.format('时间轴·缩放锚点 p → %.3f（pr，拉力 %s）', p, tostring(pull)))
        end
    end
    -- 播放头不许被甩到区间外：一旦跑出去，下一轮"以最近的边为轴"会把区间一点点推走（越漂越远）。夹回 [0,1]。
    if p < 0 then p = 0 elseif p > 1 then p = 1 end
    local newspan = span / factor
    if newspan < minspan then newspan = minspan end
    if newspan > dur then newspan = dur end
    local n0 = anchor - p * newspan
    tl_set_range(n0, n0 + newspan, string.format('%s ×%.3f', why or '缩放', factor))
end

-- 概览条平移（2026-12-26 改，照 Pr 实测 30 s / 30 min / 1h，见 docs\测量方案-Pr Alt平移-2026-12-26.md）：
--   固定像素 —— 每格让概览条的两个环一起移 px 像素（Alt=1、Shift+Alt=5），与片长/缩放档无关；
--   换到时间：滑块位置 xc = 0.5 + (c−0.5)·k、k = (1−w)/(1−u)（TL.bar_k）⇒ 每 px 时域位移 = dur/(rw·k) 秒
--   （rw = TL.rw 轨道宽，u = span/dur）。旧版是跨度比例（±10% / ±25% span），已废弃。
local function tl_pan(px, why)
    if TL.grab then TL.drop('平移') end
    local t0c, t1c = tl_span()
    local dur = mp.get_property_number('duration')
    if not t0c or not dur then return end
    local span = t1c - t0c
    if span >= dur - 1e-9 then
        notify('时间轴已经是整片（缩放之后才能平移）')
        return
    end
    local rw = tonumber(TL.rw) or 0
    if rw <= 1 then return end
    local k = (TL.bar_k and TL.bar_k(span / dur, dur)) or 1
    if not k or k ~= k or k <= 0 then k = 1 end
    local dt = (tonumber(px) or 0) * dur / (rw * k)
    local n0 = t0c + dt
    tl_set_range(n0, n0 + span, string.format('%s %+.0f px', why or '平移', px))
end

local function tl_reset(why)
    local dur = mp.get_property_number('duration')
    if not dur or dur <= 0 then return end
    tl_set_range(0, dur, why or '整片')
end

-- 动作名 → 行为：既给键位表用，也直接作为"脚本绑定"暴露（input.conf / script-binding 都能调）
local TL_ACTIONS = {
    ['tl-zoom-in']   = function() tl_zoom(TL_STEP.key or 2.0, '键位') end,
    ['tl-zoom-out']  = function() tl_zoom(1 / (TL_STEP.key or 2.0), '键位') end,
    ['tl-pan-left']  = function() tl_pan(-TL_PAN.plain, '左移') end,
    ['tl-pan-right'] = function() tl_pan(TL_PAN.plain, '右移') end,
    ['tl-reset']     = function() tl_reset('整片') end,
}
for name, fn in pairs(TL_ACTIONS) do mp.add_key_binding(nil, name, fn) end

-- 键位表里的三个默认键（绑定名带键名 keytag —— 同一个名字重复 add_key_binding 会静默替换，这是老坑）
for _, spec in ipairs(TL_KEYS) do
    local k = eff_key(spec.name, spec.key)
    if k then
        local tag = tostring(k):gsub('[^%w]', '')
        local ok, err = pcall(mp.add_key_binding, k, spec.name .. '-' .. tag, TL_ACTIONS[spec.name])
        if not ok then log('时间轴键位绑定失败：key=%s name=%s err=%s', k, spec.name, tostring(err)) end
    end
end

-- 滚轮（r46 第七轮）：Pr 是**分区**的 —— 时间轴上滚轮 = 播放头 ±1 帧，只有落在控制条
-- （圆圈横条 + 滑轨那一整条）里滚轮才缩放。指针在时间轴外（画面区/按钮栏）时滚轮不做事。
-- 这里不用 input section 分派（不同后端对 wheel 的 area 分派不一致），改成全局收 wheel 后按
-- mouse-pos 的 y 判区域：既可日志取证，也不会因为 area 不生效而让滚轮整个失效。
local TL_WHEEL_POS = nil          -- 取证钩子 tl-wheel-at 用：临时指定坐标
local function tl_bind_wheel(key, fn)
    local ok, err = pcall(mp.add_key_binding, key, 'tl-wheel-' .. tostring(key):gsub('[^%w]', ''), fn)
    if not ok then log('滚轮绑定失败 %s：%s', key, tostring(err)) end
end
local function tl_wheel_region(x, y)
    local g = TL.geo
    if not g or not x or not y then return nil end
    -- P9：槽两端各外扩了 crv（视觉半径），滚轮也要认这段，否则最外 2~4 px 是死区
    local px = 4 + (tonumber(g.cr) or 0)   -- 槽外扩了 crv+2，容差跟着放宽，最外侧不留死区
    if x < g.x0 - px or x > g.x1 + px then return nil end
    if y >= g.y_ov - 2 and y <= g.y_ov + g.h_ov + 2 then return 'con' end     -- 控制条：缩放
    if y >= g.y_tc - 2 and y <= g.rl_y + 2 then return 'axis' end            -- 刻度/标记/时间码：单帧
    return nil
end
-- 滚动跟随（NS6 11A 定论）：播放头还在区间内 → 区间不动；一旦越出区间边界，就把区间**平移**（跨度不变），
-- 让播放头回到区间内并尽量居中；贴到片头/片尾时夹边界，播放头因此无法居中（与 Pr 实测一致）。
local function tl_follow_playhead(why)
    local t0c, t1c, dur = tl_span()
    local t = mp.get_property_number('time-pos')
    if not t0c or not t1c or not t or not dur then return end
    local span = t1c - t0c
    if span >= dur - 1e-9 then return end            -- 整片：无可跟随
    if t >= t0c - 1e-9 and t <= t1c + 1e-9 then return end
    local n0 = t - span / 2
    n0 = math.max(0, math.min(n0, dur - span))
    if math.abs(n0 - t0c) < 1e-6 then return end     -- 贴边夹住后与现状相同：不重复记日志/落盘
    tl_set_range(n0, n0 + span, (why or '跟随') .. '·播放头出区间')
end

-- 播放跟随（r46 第九轮）：Pr 实测 —— 播放时区间**不动**（允许播放头跑出区间），暂停时才把区间平移、
-- 让播放头尽量居中（贴片头/片尾夹边界时只能偏侧，与越界重排同源）。另给两个用户提的模式：
--   page   = 播到区间尾就把区间头挪到旧区间尾（翻页），播放头持续播放，永不跑出区间
--   center = 始终让播放头居中（到两端做不到就放跑）
local TL_FOLLOW_T = 0
local function tl_play_follow_check(why, playing)
    local mode = tostring(o.tl_play_follow or 'pr')
    if mode == 'off' then return end
    local t0c, t1c, dur = tl_span()
    local t = mp.get_property_number('time-pos')
    if not t0c or not t1c or not t or not dur then return end
    local span = t1c - t0c
    if span >= dur - 1e-9 then return end                 -- 整片：无可跟随
    if playing == nil then playing = mp.get_property_native('pause') == false end
    if mode == 'pr' then
        if playing then return end                        -- 播放中一动不动（与 Pr 一致）
        tl_follow_playhead(why or '暂停')
        return
    end
    if mode == 'page' then
        if t > t1c - 1e-9 then
            local n0 = math.min(t1c, dur - span)          -- 区间头 = 旧区间尾；贴片尾时夹回
            if math.abs(n0 - t0c) > 1e-6 then tl_set_range(n0, n0 + span, '播放跟随(page)·翻页', false) end
        elseif t < t0c + 1e-9 then
            local n0 = math.max(0, t0c - span)
            if math.abs(n0 - t0c) > 1e-6 then tl_set_range(n0, n0 + span, '播放跟随(page)·回翻', false) end
        end
        return
    end
    local c = (t0c + t1c) / 2
    if math.abs(t - c) <= span * 0.15 then return end      -- center：15% 死区，免得每帧都挪
    local n0 = math.max(0, math.min(t - span / 2, dur - span))
    if math.abs(n0 - t0c) < 1e-6 then return end            -- 贴边时无法居中：不重复动作
    tl_set_range(n0, n0 + span, '播放跟随(center)·居中', false)
end
local function tl_follow_tick(why)
    local now = mp.get_time()
    if now - TL_FOLLOW_T < 0.15 then return end            -- 节流：time-pos 变化很密
    TL_FOLLOW_T = now
    -- 读真实 pause：暂停态 seek 出可见范围也要拉回来。
    -- 原来写死 true，pr 模式（播放中不动）会把它当成播放中直接 return 掉。
    tl_play_follow_check(why)
end
mp.observe_property('time-pos', 'number', function()
    -- why 按真实状态写：暂停下的 seek 也走这里，叫「播放」会误导排查
    tl_follow_tick(mp.get_property_native('pause') == false and '播放' or '暂停·跳转')
end)
mp.observe_property('pause', 'native', function(_, p)
    if p then tl_play_follow_check('暂停', false) end
end)
local function tl_wheel_frame(dir, steps)
    local n = math.max(1, math.floor(tonumber(steps) or 1))
    local before = mp.get_property_number('time-pos') or 0
    local fps = mp.get_property_number('estimated-vf-fps') or 30
    local tf = math.floor(before * fps + 0.5) + (dir > 0 and n or -n)
    if tf < 0 then tf = 0 end
    mp.set_property_number('time-pos', tf / fps)
    log('时间轴·滚轮刻度区 → %s %d 帧：自 %.3f 到帧 %d（%.3f）',
        dir > 0 and '前进' or '后退', n, before, tf, tf / fps)
    tl_follow_playhead('滚轮')
end
local function tl_wheel(dir)          -- dir > 0 = 滚轮向上
    local pos = TL_WHEEL_POS or mp.get_property_native('mouse-pos') or {}
    local reg = tl_wheel_region(pos.x, pos.y)
    if reg == 'axis' then
        -- 用户 2026-10-20 实测：时间轴上滚轮**向上 = 后退一帧**（与 Pr 一致），所以这里取反
        tl_wheel_frame(-dir)
    elseif reg == 'con' then
        tl_zoom(dir > 0 and TL_STEP.plain or 1 / TL_STEP.plain, dir > 0 and '滚轮上' or '滚轮下')
    else
        msg.verbose(string.format('时间轴·滚轮（区域外 x=%s y=%s）忽略', tostring(pos.x), tostring(pos.y)))
    end
end
tl_bind_wheel('wheel_up',   function() tl_wheel(1) end)
tl_bind_wheel('wheel_down', function() tl_wheel(-1) end)
-- P3（r53）：Pr 在**刻度带**上的语义与概览条不同 —— Ctrl+滚轮 = 单纯滚轮（挪 1 帧）、
-- Shift+滚轮 = 挪 5 帧；只有落在概览条上才是精细 / 粗缩放。
-- 区域外保持原来的全局缩放（画面区滚轮仍缩放时间轴），老习惯不变。
local function tl_wheel_mod(dir, kind)
    local pos = TL_WHEEL_POS or mp.get_property_native('mouse-pos') or {}
    local reg = tl_wheel_region(pos.x, pos.y)
    local tag = (kind == 'shift' and 'Shift' or 'Ctrl') .. '滚轮' .. (dir > 0 and '上' or '下')
    if reg == 'axis' then
        -- 与裸滚同向：滚轮向上 = 后退（Pr 口径），见 tl_wheel 里对 tl_wheel_frame(-dir) 的说明
        tl_wheel_frame(-dir, kind == 'shift' and 5 or 1)
        return
    end
    local step = (kind == 'shift') and TL_STEP.shift or TL_STEP.ctrl
    tl_zoom(dir > 0 and step or 1 / step, tag)
end
tl_bind_wheel('Ctrl+wheel_up',   function() tl_wheel_mod(1, 'ctrl') end)
tl_bind_wheel('Ctrl+wheel_down', function() tl_wheel_mod(-1, 'ctrl') end)
tl_bind_wheel('Shift+wheel_up',   function() tl_wheel_mod(1, 'shift') end)
tl_bind_wheel('Shift+wheel_down', function() tl_wheel_mod(-1, 'shift') end)
-- 方向照 Pr 实测：Alt+滚上 → L,R 增（向片尾）、Alt+滚下 → L,R 减（向片头）；Shift+Alt 5 px/格。
tl_bind_wheel('Alt+wheel_up',   function() tl_pan(TL_PAN.plain, 'Alt+滚轮上') end)
tl_bind_wheel('Alt+wheel_down', function() tl_pan(-TL_PAN.plain, 'Alt+滚轮下') end)
tl_bind_wheel('Shift+Alt+wheel_up',   function() tl_pan(TL_PAN.shift, 'Shift+Alt+滚轮上') end)
tl_bind_wheel('Shift+Alt+wheel_down', function() tl_pan(-TL_PAN.shift, 'Shift+Alt+滚轮下') end)

----------------------------------------------------------------------
-- r46 step2：鼠标交互 —— 刻度带单击跳转、双击回整片、点时间码行（P36：中=播放头时间戳→goto；两端=重定可见范围起/终点）
----------------------------------------------------------------------
-- mpv 没有"鼠标松开"事件，拖动类交互统一走"点一下抓起 → 移动 → 再点一下放下"。
-- 命中判定用 render_timeline 每帧存下来的几何（TL.geo）：一个 section 覆盖整块时间轴，
-- 由点击的 y 落在哪一行决定行为（时间码行 / 刻度带 / 概览条）。
TL.geo = nil
local TL_SEC = 'sm_tl_click'                              -- 时间轴本体（点击分派：时间码/刻度带/概览条）
local TL_ANY = 'sm_tl_grab_any'                           -- 抓手期间：整窗口"点哪儿都放下"
local TL_KEYSEC = 'sm_tl_grab_keys'                       -- 抓手期间：常用键"一按就放下"
local TL_LAST = { t = -10, x = -1e9 }

-- ③ 概览条三个抓取区：左圆改起点、右圆改终点、中间整体平移（一律**在概览条的尺度上跟鼠标 1:1**）。
--    mpv 没有"鼠标松开"事件 ⇒ 「点一下抓起 → 移动鼠标改范围 → 再点一下放下」。
--    用户 2026-10-13 实测反馈后修的三处：
--      · 中间平移改成跟"抓起那一刻的鼠标位置"比位移（原来拿 t0 当基准 ⇒ 手一抖整条就跳出去）
--      · 左右圆改成用概览条映射反算时间（原来用刻度尺尺度 ⇒ 一点就缩到最小、两个圆贴一起）
--      · 抓取期间**任何点击或按键**都能打断（原来只能再点圆，两圆贴一起后点不到 ⇒ 卡死）
TL.grab = nil

-- 概览条 x → 时间（与画的时候同一套映射，反过来；tl_ov_map=sqrt 也一致）
local function tl_ov_time(g, mx, kind, l0, r0)
    local f = (mx - g.x0) / math.max(1, g.rw)
    if f < 0 then f = 0 elseif f > 1 then f = 1 end
    local mode = o.tl_ov_map or 'linear'
    -- r47 修：'bar' 映射下像素位置**不是**时间比例（w=u^pow 压缩），旧写法按 f*dur 线性反解，
    -- 最小跨度时 26 px 撑开的环对应到 200+ s，一抓就甩飞（用户报「接近最小缩放时圆环漂移」）。
    -- 这里按"哪一端跟着鼠标"分别真反解，与 tl_grab_move 用的是同一套 bar_geom。
    if mode == 'bar' and TL.bar_solve and TL.bar_k then
        if kind == 'left' then
            return TL.bar_solve(g.dur, g.t1, f, 'left')
        elseif kind == 'right' then
            return TL.bar_solve(g.dur, g.t0, f, 'right')
        end
        local u = math.max(0, math.min(1, (g.t1 - g.t0) / math.max(1e-6, g.dur)))
        local k = TL.bar_k(u, g.dur)
        if k and k > 1e-6 then
            local ct = 0.5 + (f - 0.5) / k        -- 中心映射 xc = 0.5+(c-0.5)*k 的反解
            return math.max(0, math.min(1, ct)) * g.dur
        end
        return f * g.dur
    end
    if mode == 'sqrt' then
        f = f * f
    elseif mode == 'pow' then
        f = f ^ (1 / (tonumber(o.tl_ov_pow) or 1.29))
    end
    return f * g.dur
end

-- 概览条 'bar' 映射（Pr 实测定论，2026-10-28 结论见 docs/测量-Pr概览条缩放序列-2026-10-28.md）：
--   u = (t1-t0)/dur, c = (t0+t1)/(2*dur)
--   **中心线性**  xc = c                           ← 位置严格按时间比例（Pr §4.2 实测）
--   **宽度幂律**  w  = u ^ p                       ← 长度按幂律，p 见下面 TL.bar_pow
--   left = xc - w/2, right = xc + w/2，再夹到 [0,1]；点不到时以区间中心为锚撑到最小环心距。
--
-- 为什么位置和长度用两套规矩（用户 m10437 定下的四条要求）：
--   · 拖到最长 = 全片、拖到最短 = 40 帧、平移时可见范围线性跟着平移、撞端点就是片头/片尾。
--   · 位置线性 ⇒ 平移跟手、贴边语义直白；长度幂律 ⇒ 极小区间也点得中，不会「区间还在缩但条不动」。
--   · 只做线性（r49 第一版）会在高缩放等级下把条压成 0，中间横轴没法拖（用户 m10404 实测）。
--
-- p 的取法不是拟合常数，而是**让两个下限对齐**：
--   区间缩到最小跨度时 w 恰好等于最小环心距 ⇒ p = ln(W_min/rw) / ln(minspan/dur)。
--   于是 u_min ↦ W_min 天然成立，**不需要任何视觉硬撑**，「条缩不动」与「抓手消失」同时消失。
--   30 s 素材 p=1.29（条比线性窄）、30 min p=0.559（条比线性宽）—— 两端符号相反由几何决定，
--   与 Pr 上机实测的按 = 行为一致（30 s 按一次 = 条缩到 40.8%）。
--
-- 历史（别再走回头路）：
--   r44~r47：w = u^pow 且 xc = 0.5+(c-0.5)*k(u)，pow 由「最小跨度正好画成 27 px」反推。那套参数是在
--     **底部可见范围滑块**上拟合的（w = u^0.478、k = 0.52~0.96），抄到概览条上 ⇒ 长素材 u=0.87 时
--     w 已经 0.936，视觉几乎满条但时间不是 0~全长（P1 贴边不同步）。k 那一项纯属多抄。
--   r49：认定概览条对标 Pr 的**入出点标记**（ruler 蓝线，完全线性），于是把宽度也改成 u。
--     用户 m10404 纠正：mpv 的入出点标记是时间轴上那对中括号（AB 循环），概览条是**可见范围滑块**，
--     功能同构物是滑块 ⇒ 长度本来就该非线性。
--
-- 中心压缩系数 k（r54 / B1，2026-11-07）：Pr 可见范围滑块的中心**不是线性**，而是
--   xc = 0.5 + (c - 0.5) * k ,   k = (1 - w) / (1 - u)
-- 这个 k 不是拟合值，是「区间贴片头 ⟺ 条贴轨道左端」「贴片尾 ⟺ 条贴右端」两条件的**同一个解析解**：
--   t0 = 0    ⇒ c = u/2      ⇒ l = 0.5 - (1-u)k/2 - w/2 = 0 ⇒ k = (1-w)/(1-u)
--   t1 = dur  ⇒ c = 1 - u/2  ⇒ r = 0.5 + (1-u)k/2 + w/2 = 1 ⇒ 同一个 k
-- 所以两端**同时**精确贴边，不需要分段、也不需要贴边特判（贴边三支保留只为兜底）。
-- 数据：30 min 素材四样本（u=0.5 两个不同 c 给 k=0.598/0.600，公式 0.5989；u=0.25 给 0.678/0.680，
--   公式 0.6801），加上前代 30 s 短片与 60 min 素材五组历史数据，误差全部 <= 0.007。
--   ⇒ 30 s（p=1.30，w 比 u 窄，k=1.19）与 30 min（p=0.51，w 比 u 宽，k=0.60）方向相反，
--     但那是同一条公式的两个取值，不是两种现象（r44~r47 的 tl_ov_k=1.19 把它当常数，所以只能靠曲线硬掰）。
-- 旧签名只有一个 u：算不出 w 就返回 1。现在第二参数 dur 必传（取不到时 bar_pow 会退化 p=1 ⇒ k=1）。
TL.bar_k = function(u, dur)
    u = tonumber(u) or 0
    if u <= 1e-9 then return 1 end
    if u >= 1 - 1e-9 then return TL.bar_pow(dur) end   -- u -> 1 时的极限是 p（0/0）
    local w = u ^ TL.bar_pow(dur)
    if w >= 1 then return 1 end
    local k = (1 - w) / (1 - u)
    if not k or k ~= k or k <= 0 then return 1 end
    return k
end

-- 宽度幂律的指数 p。rw 取渲染时记下的轨道宽（TL.rw，见 render_timeline / tl_grab_move）。
-- 取不到 rw 时退化 p=1（线性），不会崩。
TL.bar_pow = function(dur)
    local rw = tonumber(TL.rw) or 0
    local minspan = tl_min_span()
    if rw <= 1 or not dur or dur <= minspan then return 1 end
    local umin = minspan / dur
    local wmin = TL.ov_min_px() / rw
    if umin <= 0 or umin >= 1 or wmin <= 0 or wmin >= 1 then return 1 end
    local p = math.log(wmin) / math.log(umin)
    if not p or p <= 0 or p ~= p then return 1 end
    return p
end

-- 概览条最小环心距（px）：显式配置优先，0 = 自动按系统 dpi 放大 Pr 的 22 逻辑 px。
-- mpv 的 OSD 坐标是**窗口物理像素**（display-width 报 2560 而屏幕就是 2560 物理），
-- 所以要乘 display-hidpi-scale 才能得到与 Pr 相同的视觉大小（Pr 自己是按逻辑像素布局的）。
-- ⚠️ 这里**不要**给 TL.hidpi 赋默认值：tl_init() 在下面几百行之外就可能被调用，
-- 模块级赋值会晚于它执行并把 observe 拿到的真实值覆盖成 1.0。取不到时按 1.0 兜底即可。
TL.ov_min_px = function()
    local v = tonumber(o.tl_ov_min_px) or 0
    if v > 0 then return v end
    local d = tonumber(TL.hidpi) or 1.0
    if d <= 0 then d = 1.0 end
    return math.max(6, math.floor(22 * d + 0.5))
end

TL.bar_geom = function(t0, t1, dur)
    if not dur or dur <= 0 then return 0, 1 end
    local u = math.max(0, math.min(1, (t1 - t0) / dur))
    local c = math.max(0, math.min(1, (t0 + t1) / (2 * dur)))
    local w = u ^ TL.bar_pow(dur)     -- 宽度幂律（r50）：u_min ↦ W_min，见 TL.bar_pow 的注释
    -- 贴边必须**钉住**：区间碰到片头/片尾时，那一端就固定在 0/1，宽度照旧由 u 决定。
    -- 否则中心公式（xc 带 k>1 的放大）会让"本该不动的另一端"跟着漂 —— 用户实测：
    -- 播放头 0 时拖右圆从最小到最大，左端在 16s 起右移、23s 到顶、30s 回到原位（复现：138→147→138）。
    local eps = dur * 1e-4
    local at_head = (t0 <= eps)
    local at_tail = (t1 >= dur - eps)
    local l, r
    if tostring(o.tl_ov_edge or 'pin') == 'pr' then
        -- 连续口径：贴边也用中心公式（靠下面的平移 clamp 收进 0~1），贴边瞬间不会阶跃，
        -- 代价是贴边那一端不再像素级钉死（30 s 片上约 6~21 px 的漂移）
        local xc = 0.5 + (c - 0.5) * TL.bar_k(u, dur)
        l, r = xc - w / 2, xc + w / 2
    elseif at_head and at_tail then
        l, r = 0, 1
    elseif at_head then
        l, r = 0, w
    elseif at_tail then
        l, r = 1 - w, 1
    else
        local xc = 0.5 + (c - 0.5) * TL.bar_k(u, dur)
        l, r = xc - w / 2, xc + w / 2
    end
    if l < 0 then r, l = r - l, 0 end
    if r > 1 then l, r = l - (r - 1), 1 end
    if l < 0 then l = 0 end
    if r > 1 then r = 1 end
    return l, r
end

-- 'bar' 模式的反解：一端时间固定，二分求另一端，使那一端的归一化位置等于 target
-- （t0 增大 ⇒ 左端右移；t1 增大 ⇒ 右端右移，两边都单调，可以直接二分）
TL.bar_solve = function(dur, fixed, target, side)
    local lo, hi
    if side == 'left' then lo, hi = 0, fixed else lo, hi = fixed, dur end
    if hi <= lo then return fixed end
    for _ = 1, 42 do
        local mid = (lo + hi) / 2
        local cur
        if side == 'left' then
            cur = TL.bar_geom(mid, fixed, dur)
        else
            local _, rr = TL.bar_geom(fixed, mid, dur)
            cur = rr
        end
        if cur < target then lo = mid else hi = mid end
    end
    return (lo + hi) / 2
end

-- 'bar' 模式的反解（第二段）：以播放头为轴两圆对称，反解"跨度"使指定一端正好落在 target 上
-- （跨度变大 ⇒ 两端一起往两边铺，目标端的归一化位置单调递增，仍可二分）
TL.bar_solve_center = function(dur, tph, target, side)
    local lo = tl_min_span()
    local hi = math.min(2 * tph, 2 * (dur - tph))
    if hi <= lo then return nil end
    local function pos(sp)
        local l, r = TL.bar_geom(tph - sp / 2, tph + sp / 2, dur)
        return side == 'left' and l or r
    end
    -- 端点位置随跨度的单调方向取决于抓哪一端：抓右端（r）跨度越大越靠右；
    -- 抓左端（l）跨度越大越靠左 ⇒ 二分方向必须反着走。
    -- （r46 第十八轮修：原来一律按"越大越靠右"处理，抓左端时永远返回最小跨度，
    --   表现就是左圆一进同动立刻缩到最小区间。）
    local inc = (side ~= 'left')
    local q0, q1 = pos(lo), pos(hi)
    if inc then
        if q0 >= target then return lo end
        if q1 <= target then return hi end
    else
        if q0 <= target then return lo end
        if q1 >= target then return hi end
    end
    for _ = 1, 42 do
        local mid = (lo + hi) / 2
        local q = pos(mid)
        if inc then
            if q < target then lo = mid else hi = mid end
        else
            if q > target then lo = mid else hi = mid end
        end
    end
    return (lo + hi) / 2
end

-- 'bar' 模式的反解（像素钉死，Pr 上机实测定论：拖右圆时左端像素不动、左端时间微调 12~16 帧）
-- anchor = 抓起时"另一端"的归一化位置（抓右端 ⇒ anchor 是左端 l0）；target = 被拖端的目标位置
-- w = b-a 定 u，u 定 span；xc = (a+b)/2 定 c，再由 c 定时中 ⇒ 两端时间。
TL.bar_solve_px = function(dur, anchor, target, side, minw, edge)
    if not dur or dur <= 0 or not anchor then return nil end
    -- P1 线性化：a/b 本身就是时间占比，宽度 w = b-a 直接就是 u，不需要再开 1/pow 次方。
    local a, b
    if side == 'right' then a, b = anchor, target else a, b = target, anchor end
    -- 鼠标被拖出概览条的 x 范围时，target 会跑到 [0,1] 之外。以前这里直接走到下面 u>1 ⇒ return nil，
    -- 调用方拿不到 pa 就退回旧式子，端点原地不动 —— 用户报的「鼠标一移出时间轴范围就锁死」。
    -- 越界按整片处理（拖到条外 = 要全片），钉住那头不动，拖动继续跟手。
    if b - a > 1 then
        if side == 'right' then b = a + 1 else a = b - 1 end
    end
    if minw and b - a < minw then          -- 跨度触底：宽度锁在最小跨度上，钉住端仍然不动
        if side == 'right' then b = a + minw else a = b - minw end
    end
    local w = b - a
    if w <= 1e-6 then return nil end
    -- 宽度幂律的反解：w = u^p ⇒ u = w^(1/p)（p=1 时就是线性，跳过开方省一点）
    local pw = TL.bar_pow(dur)
    local u = (pw ~= 1) and (w ^ (1 / pw)) or w
    if u > 1 then return nil end
    local span = u * dur
    -- 贴片头/片尾：绘制那边是**钉死**那一端（l=0,w 或 1-w,1），反解必须走同一条式子。
    -- 以前一律用中心公式，贴头时 anchor=0 ⇒ 解出中心 ct≈(0+w)/2 ⇒ 1 h 素材上直接跳到 57 s，
    -- 表现就是「接近最小缩放时一抓就漂」（用户 m04083）。
    -- 贴边式子只在"**钉死**那一端贴边"时才成立：抓右端 ⇒ 钉死左端 ⇒ 只有左端贴 0 才走 head；
    -- 抓左端 ⇒ 钉死右端 ⇒ 只有右端贴 dur 才走 tail。以前不分抓哪端都看抓取时的 edge，
    -- 于是"区间贴片头时抓左端"（左端本来就在 0）会被强行拉回 0，右端跟着乱跳（用户 m04610）。
    if (edge == 'head' and side == 'right') or (side == 'right' and anchor <= 1e-9) then
        return 0, math.min(dur, span)
    elseif (edge == 'tail' and side == 'left') or (side == 'left' and anchor >= 1 - 1e-9) then
        return math.max(0, dur - span), dur
    end
    -- 中心反解：xc = 0.5 + (c-0.5)k ⇒ c = 0.5 + (xc-0.5)/k（与 TL.bar_geom 的绘制式子必须同源，
    -- 否则又是 P4 那个「绘制与反解不同源」的老毛病）
    local kc = TL.bar_k(u, dur)
    local xc = (a + b) / 2
    local c = (kc and kc > 1e-6) and (0.5 + (xc - 0.5) / kc) or xc
    if c < 0 then c = 0 elseif c > 1 then c = 1 end
    local mid = c * dur
    return mid - span / 2, mid + span / 2
end

-- P33-c（2026-12-27）：转嫁「跨过 pn=0.5」时的刹车 —— 求使区间中心 = 播放头（即 pn 恰为 0.5）的宽度 w*。
-- 前提：钉住端像素 anchor 固定（side = 被移动的那一端：'left' 动左端 ⇒ xc = anchor − w/2；'right' 动右端 ⇒ xc = anchor + w/2）。
-- u = w^(1/pw)（与 bar_geom 同源）→ span = u·dur，c = 0.5 + (xc−0.5)/k(u) → mid = c·dur。
-- 在 [wmin, wmax] 上 mid 对 w 单调（left ↓ / right ↑）⇒ 二分；两端不变号（无根）返回 nil（不刹车）。
TL.bar_w_for_center = function(dur, anchor, side, tph, wmin)
    if not (dur and dur > 0 and anchor and side and tph and wmin) then return nil end
    local wmax = (side == 'left') and anchor or (1 - anchor)
    if wmax <= wmin then return nil end
    local pw = TL.bar_pow(dur)
    local function mid_of(w)
        local u = (pw ~= 1) and (w ^ (1 / pw)) or w
        local span = u * dur
        local xc = (side == 'left') and (anchor - w / 2) or (anchor + w / 2)
        local kc = TL.bar_k(u, dur)
        local c = (kc and kc > 1e-6) and (0.5 + (xc - 0.5) / kc) or xc
        if c < 0 then c = 0 elseif c > 1 then c = 1 end
        return c * dur, span
    end
    local m0 = mid_of(wmin)
    local m1 = mid_of(wmax)
    if side == 'left' then
        if not (m0 >= tph and m1 <= tph) then return nil end
    else
        if not (m0 <= tph and m1 >= tph) then return nil end
    end
    local lo, hi = wmin, wmax
    for _ = 1, 48 do
        local m = (lo + hi) / 2
        local mm = mid_of(m)
        if side == 'left' then
            if mm > tph then lo = m else hi = m end
        else
            if mm < tph then lo = m else hi = m end
        end
    end
    local w = (lo + hi) / 2
    local _, span = mid_of(w)
    return w, span
end
-- Pr 式时间码输入：纯数字时**从右往左**两位一组读 = [时][分][秒][帧]，帧数超过 fps 自动进位
-- 2200 → 22 秒 0 帧；120000 → 12 分 0 秒 0 帧；2245 @30fps → 23 秒 15 帧
-- 带分隔符的（00:00:22:00 / 22.5 / 1:02:03）仍走导入侧那套 parse_time，两边规则不互相污染。
TL.parse_tc = function(str, fps)
    local s = tostring(str or ''):gsub('%s', '')
    if s == '' then return nil end
    if s:match('^%d+$') then
        local fi = tonumber(fps) or 25
        if fi < 1 then fi = 1 end
        local n = #s
        -- P30（2026-12-27 修）：右对齐「两位一组」的**最左一组可以只有 1 位**（50000 = 5 分 0 秒 0 帧）。
        -- 旧写法要求这一格恰好占满 len 位，位数不够就整格返回 0 ⇒ 50000 的「分」位算成 0 ⇒ 跳到 0 秒；
        -- 顺带 hh = part(6, n) 的 a 恒为 −5 ⇒ 小时位从来读不出来，这里一并修好（1050000 → 1:50:00）。
        local function part(from, len)                  -- 从右往左数第 from 位（0=末位）起，往左取 len 位（不足就取到开头）
            local hi = n - from
            if hi < 1 then return 0 end
            local lo = math.max(1, hi - len + 1)
            return tonumber(s:sub(lo, hi)) or 0
        end
        local fr = part(0, 2)
        local ss = part(2, 2)
        local mm = part(4, 2)
        local hh = part(6, n)
        return hh * 3600 + mm * 60 + ss + fr / fi       -- fr/fi 自动进位（45 帧 @30 = 1.5 秒）
    end
    return parse_time(s, fps)
end

local function tl_grab_sections(on)
    local w, h = osd_size()
    if on then
        mp.commandv('disable-section', TL_SEC)          -- 抓取期间点哪儿都是"放下"，不再走点击分派
        mp.set_mouse_area(0, 0, w, h, TL_ANY)           -- 整个窗口都算"放下"（点别处也能退出）
        mp.commandv('enable-section', TL_ANY)
        mp.commandv('enable-section', TL_KEYSEC)
    else
        mp.set_mouse_area(0, 0, 0, 0, TL_ANY)
        mp.commandv('disable-section', TL_ANY)
        mp.commandv('disable-section', TL_KEYSEC)
        mp.commandv('enable-section', TL_SEC)
    end
end

TL.drop = function(why)                                  -- 放下：保留当前范围，只结束抓取
    if not TL.grab then return end
    TL.grab = nil
    tl_grab_sections(false)
    -- 分段取证：一次拖动 = 一行 BEGIN + N 行逐帧 + 一行 END（只在 tl_dbg=file 时写）
    if TL.dbg_file then
        TL.dbg_file:write(string.format('tlgrab END   %s  reason=%s\n', os.date('%H:%M:%S'), tostring(why or '点击')))
        TL.dbg_file:flush()
    end
    msg.verbose('时间轴·放下（' .. tostring(why or '点击') .. '）')
    render_timeline()
end

TL.abort = function(why)                                 -- 放弃：回到抓起前的范围
    if not TL.grab then return end
    local gr = TL.grab
    TL.grab = nil
    tl_grab_sections(false)
    if TL.dbg_file then
        TL.dbg_file:write(string.format('tlgrab END   %s  reason=ESC\n', os.date('%H:%M:%S')))
        TL.dbg_file:flush()
    end
    tl_set_range(gr.t0, gr.t1, '放弃抓取（' .. tostring(why or 'ESC') .. '）')
end

local function tl_grab_start(g, mx)
    local kind = 'mid'
    -- 圆直径约 12 px，命中半径放大到 1.1 倍（tl_hit_px），圆看着抓不住的问题就解决了
    -- 圆半径随窗口缩放走（cr = 3.6*s），大窗口上圆更大，命中半径要跟着长，否则圆的左右边缘点不中
    -- r47：命中半径回到**视觉尺寸**（圆半径 cr + 描边 2），与眼睛看到的一样大。
    -- 老的"放大到 13 px + 贴边再补一倍"是把中间横条也吃掉的主要来源：最小跨度下亮段只有 26 px，
    -- 两端各占 13 px 就一点不剩 ⇒ 中间的圆拖不动。现在下限 26 px 已留出约 14 px 空隙，不必再抢。
    local hitr = tonumber(o.tl_hit_px) or 0
    if hitr <= 0 then hitr = (g.cr or 4) + 2 end
    local hrl, hrr = hitr, hitr
    local dl = math.abs(mx - g.wx0)
    local dr = math.abs(mx - g.wx1)
    if dl <= hrl and dl <= dr then kind = 'left'
    elseif dr <= hrr then kind = 'right' end
    local gl0, gr0
    if (o.tl_ov_map or 'linear') == 'bar' and TL.bar_geom then gl0, gr0 = TL.bar_geom(g.t0, g.t1, g.dur) end
    -- 播放头位置只取抓起那一刻的快照：播放中拖动时 time-pos 一直在变，按实时值算 p0 会让
    -- “播放头在正中就对称缩放”的门槛忽过忽不过
    local tph0 = tonumber(mp.get_property_number('time-pos'))
    local p00 = (tph0 and tph0 > g.t0 + 1e-9 and tph0 < g.t1 - 1e-9) and (tph0 - g.t0) / (g.t1 - g.t0) or nil
    TL.grab = { kind = kind, t0 = g.t0, t1 = g.t1, base = tl_ov_time(g, mx, kind, gl0, gr0), mx0 = mx,
                l0 = gl0, r0 = gr0, tph = tph0, p0 = p00 }
    tl_grab_sections(true)
    if TL.dbg_file then
        TL.dbg_file:write(string.format('tlgrab BEGIN %s  k=%s dur=%.3f t0=%.3f t1=%.3f mx=%.1f\n',
            os.date('%H:%M:%S'), kind, g.dur, g.t0, g.t1, mx))
        TL.dbg_file:flush()
    end
    msg.verbose(string.format('时间轴·抓起 %s（%.3f ~ %.3f，鼠标处 %.3f）：移动鼠标改范围，点任意处/按任意键放下，ESC 放弃',
        kind == 'left' and '左端' or (kind == 'right' and '右端' or '整段'), g.t0, g.t1, TL.grab.base))
    render_timeline()
end

local function tl_grab_move(g, mx)
    local gr = TL.grab
    if not gr then return end
    if g.rw and g.rw > 1 then TL.rw = g.rw end   -- 拖动时的轨道宽可能与上一帧渲染不同（拖动中重绘有延迟）
    local minspan = tl_min_span()
    local n0, n1 = gr.t0, gr.t1
    local pn                                   -- p = 播放头在当前区间里的位置（只有 bar 模式算）
    -- 被抓那端已经贴住它那一侧的轨道端点、鼠标还在继续往轨道外推 ⇒ 本次拖动到此为止。
    -- 用户 2026-11-08 定的口径：「冻结」只允许以「取消激活」的形式存在，不许把区间按在原地。
    local edge_out = false
    local target = 0                           -- 抓手的归一化位置（bar 模式解出来，日志也要用）
    local dbg = tostring(o.tl_dbg or 'off')     -- 'off' | 'log' | 'file'：取证用，每帧一行
    if (o.tl_ov_map or 'linear') == 'bar' and TL.bar_geom and TL.bar_solve then
        -- 'bar' 模式：抓手的 x 不是"时间尺度"，必须按映射反解（否则画的和点的错位）
        -- 不钳在 [0,1]：鼠标拖出条的左右边界后仍要能继续带动端点（多留半条宽的余量），
        -- 越界量交给 TL.bar_solve_px 按"整片/最小跨度"收口。
        target = math.max(-0.5, math.min(1.5, (mx - g.x0) / math.max(1, g.rw)))
        local feel = tostring(o.tl_grab_feel or 'pr')
        local tph = gr.tph or tonumber(mp.get_property_number('time-pos'))
        local inr = (tph and tph > gr.t0 + 1e-9 and tph < gr.t1 - 1e-9) and true or false
        local span0 = gr.t1 - gr.t0
        local p0 = gr.p0 or (inr and (tph - gr.t0) / span0 or nil)   -- 抓起时（tl_place 的 pr 两阶段用它）
        -- 两阶段判据用**当前区间**算（播放头取抓起时快照 TL.grab.tph，免得播放中漂移）：
        -- 拖动时区间一直在变，p 会连续地从 0 漂到 0.5，到中点附近就切进“两圆对称”，离开就退回单动。
        -- 进用 0.02、出用 0.05（迟滞），状态记在 gr.sym —— 这样“拖到一半进入同动”和“退出同动”都成立。
        local span_cur = math.max(1e-9, g.t1 - g.t0)
        pn = (tph and tph > g.t0 + 1e-9 and tph < g.t1 - 1e-9) and (tph - g.t0) / span_cur or nil
        -- P27（2026-12-27 修）：pn 用**开区间**，播放头正好压在区间端点上时是 nil
        -- （用户 A-三-1 左环：@0 s 抓左环，tph=0 == g.t0 ⇒ pn=nil、inr=false）⇒ pn_arm
        -- 永不置位 ⇒ 不转嫁 ⇒ 单动 anchor=gr.r0=1 走贴尾快捷分支，把右端钉在 1800。
        -- 这里另算一份「含端点」的 pn_edge（钳在 [0,1]），**只喂 pn_arm**；inr / pn 不动
        -- （同动窗口 crossed_half/in_win 与落位逻辑仍看 pn，其它行为不变）。
        local pn_edge = (tph and tph >= g.t0 - 1e-9 and tph <= g.t1 + 1e-9)
            and math.max(0, math.min(1, (tph - g.t0) / span_cur)) or nil
        -- P2①：进同动（以播放头为轴对称缩放）的提前窗口。跨度只在 pn 恰好到 0.5 时
    -- 才保证 <= hi（hi = min(2*tph, 2*(dur-tph))），窗口越宽、进入那一刻被 min(跨度,hi)
    -- 钳掉的量越大 ⇒ 另一端瞬间左移。实测 EPS=0.02 时跳幅可达跨度的 4%（0~30@10 抓左圆：
    -- 0~20.791 一帧变 0~20.000，跳 0.791 s）。收窄到 0.002（约等于一帧的 pn 变化量）后
    -- 跨过 0.5 的情形由 crossed_half 兜住，不会因此进不去。
    local EPS = 0.002
        -- 按"新跨度 sp 该摆在哪里"落位（越界/最小跨度交给 tl_clamp_range）：
        --   · 播放头在正中 → 两圆对称于播放头（缩、放都对称）
        --   · 播放头在区间外 → 被抓那端动
        --   · 其它位置：缩 → 远端动、近端钉住；放 → 被抓那端动、另一端钉住
        --   · 收缩越过中点 → 以播放头为轴（切换点连续）
        local function tl_place(sp, grab)
            local s2 = math.max(minspan, sp)
            local a, b
            if p0 == nil then
                if grab == 'left' then a, b = gr.t1 - s2, gr.t1 else a, b = gr.t0, gr.t0 + s2 end
            elseif math.abs(p0 - 0.5) <= EPS then
                a, b = tph - s2 / 2, tph + s2 / 2
            elseif s2 < span0 - 1e-9 then
                if p0 < 0.5 then a, b = gr.t0, gr.t0 + s2 else a, b = gr.t1 - s2, gr.t1 end
            else
                if grab == 'left' then a, b = gr.t1 - s2, gr.t1 else a, b = gr.t0, gr.t0 + s2 end
            end
            if a < 0 then b, a = b - a, 0 end
            if b > g.dur then a, b = a - (b - g.dur), g.dur end
            if a < 0 then a = 0 end
            if b > g.dur then b = g.dur end
            if p0 and math.abs(p0 - 0.5) > EPS and b - a > 1e-6 then
                local crossed
                if p0 < 0.5 then crossed = (tph - a) > 0.5 * (b - a) else crossed = (b - tph) > 0.5 * (b - a) end
                if crossed then
                    local s3 = math.max(minspan, math.min(b - a, 2 * tph, 2 * (g.dur - tph)))
                    a, b = tph - s3 / 2, tph + s3 / 2
                    if a < 0 then b, a = b - a, 0 end
                    if b > g.dur then a, b = a - (b - g.dur), g.dur end
                end
            end
            return a, b
        end
        -- 播放头落在区间正中（|p0-0.5|<=EPS）：两圆以播放头为轴对称缩放（Pr 两阶段的第一段，
        -- mouse 手感也要保留；不这样做时抓右圆只会缩右边，播放头会被挤到边上）
        local sym
        local lim = gr.sym and 0.05 or EPS
        -- Pr 口径：播放头在区间内时，“缩小”只允许让播放头朝中点移动。
        -- p<0.5 时右移左圆、p>0.5 时左移右圆都会让播放头远离中点 —— Pr 不允许这种操作，
        -- 而是让“抓的那个圆不动、把另一个圆移过来”，也就是先把播放头拉到 p=0.5 再两圆同动。
        -- 方向必须看“鼠标相对上一帧往哪动”，不能拿鼠标和当前端点比：
        -- 同动之后端点被摆到别处，回拖（放大）也会被判成“在缩小”，于是误触发转嫁、区间乱跳。
        local prev_mx = gr.mx_prev or gr.mx0 or mx
        local dpx = mx - prev_mx
        -- P22（2026-12-26 修）：转嫁的入场判据加死区 —— 位移要「同向连续 2 帧、累计 ≥ 1.5 px」
        -- 才承认是「缩小」。旧写法 dpx 超出 0.5 px 就翻面：快拖时一帧回弹 1~2 px 被当成缩小
        -- ⇒ 误转嫁（B1 二-2右 146 帧里 112 帧转嫁）；双击回全片后 ±1 px 也决定 tr 真/假。
        -- 1.5 px 必须小于最慢拖步长（B2 一-1左 dpx = 1,3,6,4,9… ⇒ 两帧累计 4 px 已过线）；
        -- 退场（growing）不加死区，保持退出转嫁只滞后 0 帧。
        local dsign = (dpx > 0.5) and 1 or ((dpx < -0.5) and -1 or 0)
        if dsign ~= 0 and dsign == (gr.dsign or 0) then
            gr.dpx_acc = (gr.dpx_acc or 0) + dpx
            gr.dpx_n = (gr.dpx_n or 1) + 1
        elseif dsign ~= 0 then
            gr.dpx_acc, gr.dpx_n = dpx, 1
        else
            gr.dpx_acc, gr.dpx_n = 0, 0
        end
        gr.dsign = dsign
        local confirmed = (gr.dpx_n or 0) >= 2 and math.abs(gr.dpx_acc or 0) >= 1.5
        -- P33（2026-12-27 修）：转嫁判据从「缩小方向」泛化成「拖动方向把 pn 推离 0.5」——
        -- 与抓哪端无关（Pr 实测：pn<0.5 时抓右环右拖也转嫁：右环钉住、左环向左，pn→0.5 后进同动）。
        -- ① pn_side：播放头在 0.5 哪一侧（-1 左 / +1 右）。pn 有效时每帧刷新，pn 为 nil 时沿用
        --    （原 pn_arm 的锁存语义）；|pn-0.5|<=EPS 视为居中 ⇒ 清 nil（同动段的浮点噪声不当 away）。
        if inr and pn then
            if pn < 0.5 - EPS then gr.pn_side = -1
            elseif pn > 0.5 + EPS then gr.pn_side = 1
            else gr.pn_side = nil end
        elseif pn_edge and (pn_edge <= 1e-9 or pn_edge >= 1 - 1e-9) then
            -- P33 修：播放头压在区间**端点**时沿用旧口径（与 kind 绑定）——
            -- 只有「播放头在这一端、且抓的也是这一端」才 arm（三-1左 ✓ 转嫁；三-2右 不 arm → 单动到全片；
            -- 否则 pn_edge=0 会让三-2右 也 away → 卡死在 [0,1.333]）。
            local arm = (pn_edge < 0.5 and gr.kind == 'left') or (pn_edge > 0.5 and gr.kind == 'right')
            gr.pn_side = arm and (((pn_edge < 0.5) and -1) or 1) or nil
        end
        -- ⑥ 被拖端贴边 + 向外推 ⇒ 仍走 P19 的冻结 / 6 px 触边取消（刻意与 Pr 的转嫁不同，用户 2026-12-27 认）
        local eps_b = g.dur * 1e-4
        local out_push = (gr.kind == 'left' and g.t0 <= eps_b and dpx < -0.5)
            or (gr.kind == 'right' and g.t1 >= g.dur - eps_b and dpx > 0.5)
        -- ① away：方向把 pn 推离 0.5。② 本次拖动进过同动（gr.had_sym）之后不再转嫁
        --    （撞 hi_eff 后的单动段 pn 自然掉离 0.5，不能误转嫁 —— 自述 一-2右「同动→单动→全片」）
        local away_dir = gr.pn_side and ((gr.pn_side < 0 and dpx > 0.5) or (gr.pn_side > 0 and dpx < -0.5))
        -- ⑥b 余量闸：转嫁要把「另一端」镜像移动（kind left → 动右端；kind right → 动左端）。
        -- 那一端已在它要去的那侧边界 ⇒ 无路可走 ⇒ 不转嫁（Pr 口径：四-2左 @30min 抓左环向左 = 单动到全片；
        -- 否则 target_eff 钳到 1 → 区间冻结在 [1798.667,1800]）。
        local trans_room = true
        if away_dir then
            if gr.kind == 'left' then
                if dpx < 0 then trans_room = (g.t1 < g.dur - eps_b) else trans_room = (g.t1 - g.t0 > minspan + 1e-9) end
            elseif gr.kind == 'right' then
                if dpx > 0 then trans_room = (g.t0 > eps_b) else trans_room = (g.t1 - g.t0 > minspan + 1e-9) end
            end
        end
        local away = confirmed and away_dir and trans_room and not gr.had_sym and not out_push
            and (gr.kind == 'left' or gr.kind == 'right')
        -- ③ 转嫁粘滞到鼠标「相对入场方向」反向为止（不再看 kind 的 growing —— 新方向的转嫁就是旧 growing）
        local rev = gr.trans and gr.trans_sign and (dpx * gr.trans_sign < -0.5)
        local illegal = (gr.trans and not rev and not gr.had_sym) or away
        -- P26：死区还没确认的「将要转嫁」帧先不动区间（只累计 dpx），否则先走一帧单动再弹回。
        -- P33：方向放宽到 away_dir（含放方向）；同样受 had_sym / out_push 约束。
        local trans_pending = (not gr.trans) and (not confirmed) and away_dir and trans_room and (dsign ~= 0)
            and not gr.had_sym and not out_push
        -- 转嫁刚生效的那一帧：把**当前**两端像素与**当前**鼠标位置记成基准。
        -- P33 ⑦：l0/r0 也刷新成当前像素 —— 再入场时 anchor 若是上次退出时的旧像素会跳回旧跨度。
        if illegal and not gr.trans and TL.bar_geom then
            gr.mx_ref = mx
            gr.l_ref, gr.r_ref = TL.bar_geom(g.t0, g.t1, g.dur)
            gr.l0, gr.r0 = gr.l_ref, gr.r_ref
            gr.trans_sign = (dpx > 0) and 1 or -1
        end
        -- 真正退出转嫁的那一帧：锚点换成当前像素、并记下“端点 − 鼠标”的偏移，
        -- 单动从当前位置继续跟手，否则切回单动时端点会跳到抓起时的老位置。
        if gr.trans and rev and TL.bar_geom then
            gr.l0, gr.r0 = TL.bar_geom(g.t0, g.t1, g.dur)
            gr.mx_off = ((gr.kind == 'right') and gr.r0 or gr.l0) - target
            gr.mx_off_decay = false                            -- 转嫁的偏移要一直带着（位移基准），别衰减
            gr.mx_ref, gr.l_ref, gr.r_ref = nil, nil, nil     -- 下次转嫁重新取基准
            gr.trans_sign = nil
        end
        -- 抓中段（mid）永远是整体平移：播放头在区间正中时也让 mid 进对称的话，横轴就拖不动了
        -- 除了"落在 0.5 附近"的窗口，**跨过 0.5** 也算进入：鼠标快拖时一帧能跨过整个窗口
        -- （0.02 窗口在 0~15 上只有 0.3 s），跨过去就再也回不来，用户看到的是"有概率进不去"。
        local crossed_half = pn ~= nil and gr.pn_prev ~= nil and ((gr.pn_prev - 0.5) * (pn - 0.5) <= 0)
        local in_win = pn ~= nil and (math.abs(pn - 0.5) <= lim or crossed_half)
        -- P13：同动段一旦进入就由 gr.sym_ready 保持，不再要求 pn 落回窗口。
        -- 像素中心固定之后，区间中心 ≠ 播放头，pn 必然偏离 0.5 ⇒ 若还按 pn 判，第二帧就掉回单动。
        -- P23（2026-12-26 修）：撞 hi_eff 之后的 sym_block 不再锁死到松手 ——
        -- 只要用户回头拖（反方向位移超过 1.5 px 死区）就放开；仍沿原方向往外拖时保持锁定
        -- （否则 at_top 的下一帧又会进同动再撞，进出抖动 = P15 原病）。
        if gr.sym_block and ((gr.kind == 'right' and dpx < -1.5) or (gr.kind == 'left' and dpx > 1.5)) then
            gr.sym_block = nil
        end
        if gr.kind ~= 'mid' and (in_win or gr.sym_ready) and not gr.sym_block and TL.bar_solve_center then            local hi = math.min(2 * tph, 2 * (g.dur - tph))
            -- 同动段：**区间中心（时间）固定 + 宽度线性**（P13 修正，2026-11-08）。
            -- Pr 实测：宽度变化恒 2 × 鼠标位移、区间中心不动（q/w/v/u/x 五组零例外）。
            -- 但 Pr 的时间轴是线性映射，那里「两端像素对称」与「时间中心不动」是同一件事；
            -- mpv 的概览条是幂律（k=(1−w)/(1−u) 随宽度变），两者只能取一个。
            -- 取时间中心：用户报的 bug 正是「不以区间中心为轴」——上一版锁像素中心，
            -- 30 min 素材从全片缩到最小档时中心从 298 漂到 461，公式验算 460.0 与实测吻合。
            -- 代价：两端像素速度不等（同一趟拖动左环约走 326 px、右环约 154 px，鼠标 240 px）。
            --   ① 宽度每帧从起手基准线性推进：w = w0 + 2·dir·(target − mx0)，dir 抓左端为 −1；
            --   ② 中心是**时间**量 gr.sym_mid，起手时定死，整个同动段不再变。
            -- 旧实现按**时间**推（d = Δtarget·C·dur 秒）：固定时间增量换来的宽度变化是
            -- p·u^(p−1)·Δu，u→0 时发散、u→1 时收缩，同一趟拖动里环速 6.92× 掉到 0.80×，
            -- 就是用户报的「弹弓感」（P13 / P12）。
            if gr.sym_ready == nil then
                -- 轴心 = **播放头 tph**（不是当前区间中心）：区间中心取的是进入那一帧的快照，
                -- 而「pn 恰好 0.5」只发生在两帧之间 ⇒ 快照永远错过冲，过冲量随鼠标速度变化
                -- （实测慢拖偏 1.79 s、快拖偏 9.36 s，且每次拖动落点都不一样）。
                -- 对齐 tph 把这笔过冲从「永久位置误差」换成「进入瞬间的一次平移」，之后锁死。
                local hi_eff = 2 * math.min(tph, g.dur - tph)
                local sp_cur = math.min(g.t1 - g.t0, hi_eff)
                if sp_cur >= minspan - 1e-9 then
                    gr.sym_ready = true
                    gr.had_sym = true                 -- P33 ②：本次拖动进过同动 ⇒ 之后不再转嫁
                    gr.sym_sp0, gr.sym_mx0 = sp_cur, target
                    gr.sym_w0 = (sp_cur / g.dur) ^ TL.bar_pow(g.dur)
                    gr.sym_c0, gr.sym_hi = tph / g.dur, hi_eff
                    gr.sym_mid = tph
                    gr.sym_prev = { tph - sp_cur / 2, tph + sp_cur / 2 }
                    sym = sp_cur
                else
                    -- 保留 nil 让它下一帧继续重试；这里不能动 l0/r0，否则单动拖动会把锚点带着走
                    gr.sym_ready = nil
                end
            elseif gr.sym_ready then
                local pw = TL.bar_pow(g.dur)
                local umin = math.max(minspan / g.dur, 1e-9)
                local umax = math.max(umin, math.min(1, (gr.sym_hi or g.dur) / g.dur))
                -- 方向符号：抓右端时「鼠标右移 = 变宽」，抓左端时「鼠标左移 = 变宽」。
                -- 缺了它，抓左端向外的每一帧都在缩窄，到 wmin 就被钳死 ⇒ 最小档抓起左环
                -- 往外拖「没有任何效果」（30 min 素材播放头 @5:00 实测：整趟拖动区间零变化）。
                local sym_dir = (gr.kind == 'left') and -1 or 1
                local want_w = (gr.sym_w0 or 0) + 2 * sym_dir * (target - (gr.sym_mx0 or target))
                local w = want_w
                local wmin, wmax = umin ^ pw, umax ^ pw
                if w > wmax then w = wmax elseif w < wmin then w = wmin end
                local u = (pw ~= 1) and (w ^ (1 / pw)) or w
                local sp = u * g.dur
                local mid = gr.sym_mid or tph
                -- 「到顶」有两条路：解出的宽度先顶到 wmax（幂律下必然先发生 —— w 被钳住之后
                -- 区间永远越不了界，只判越界的话这个分支是死代码，实测 0~600 之后就此不动），
                -- 或者区间真的越界了。两种都算撞上限。
                local at_top = want_w >= wmax - 1e-12
                if at_top or mid - sp / 2 < -1e-9 or mid + sp / 2 > g.dur + 1e-9 then
                    -- P21③（2026-12-26，用户拍板）：撞 hi_eff 时**先贴住轨道端点的那一端**（pin_side）
                    -- 如果正是「被抓的那一端」⇒ 按 P16 口径：贴住 + 6 px 取消，**不转单动**；
                    -- 否则才转单动继续放大（P15）。pin_side 由 tph 的左右半决定（同动轴心 = tph）：
                    -- tph < dur/2 ⇒ 左端先贴 0；tph > dur/2 ⇒ 右端先贴 dur；正中 ⇒ 两端同时到（nil ⇒ 转单动）。
                    local pin_side = (tph < g.dur - tph) and 'left' or ((tph > g.dur - tph) and 'right' or nil)
                    if pin_side == gr.kind then
                        -- 留在同动（不切单动、不设 sym_block）：本帧仍按 clamped 的 hi_eff 落位 [top0,top1]，
                        -- 之后每帧同样落在这；at_end 会看到被抓端贴边 ⇒ edge_pin ⇒ 再外推 6 px ⇒ TL.drop。
                        sym = math.max(minspan, math.min(gr.sym_hi or hi, g.dur))
                    else
                        -- 撞到对称上限（= 一端贴住轨道端点）：不是终点，转回单动继续跟手（P15 口径）。
                        -- P20（2026-12-26 修）：切单动之前本帧**先落到最大对称跨度 hi_eff**（一端恰好
                        -- 贴住轨道端点）。旧写法本帧不落位、沿用上一帧「离上限差一步」的区间，
                        -- 锚点 l0/r0 就停在那差一步的像素上（A 0.0018 / B1 0.0142 / D 0.0007 /
                        -- B1 二-2左 r0 0.9707 / D 0.9989）⇒ 单动沿它走，到全片永远差一截
                        -- （5.916 / 46.191 / 4.553 / 88.2 / 7.06 s）。落到 hi_eff 之后 l0=0 或 r0=1 精确，
                        -- 单动走 :3518/:3520 快捷分支 ⇒ 残差 0。
                        local sp_top = math.max(minspan, math.min(gr.sym_hi or hi, g.dur))
                        local top0 = math.max(0, mid - sp_top / 2)
                        local top1 = math.min(g.dur, mid + sp_top / 2)
                        gr.sym_ready, gr.sym_prev = nil, nil
                        gr.sym_block = true            -- 本次拖动不再进同动（P23：反向拖即放开）
                        gr.l0, gr.r0 = TL.bar_geom(top0, top1, g.dur)
                        -- 位置连续靠一个**常量偏移**，用**像素域**的端点位置（同动与反解同一套映射）。
                        gr.mx_off = ((gr.kind == 'right') and gr.r0 or gr.l0) - target
                        gr.mx_off_decay = false
                        gr.sym_fall = true
                        gr.sym_top0, gr.sym_top1 = top0, top1
                        sym = nil
                    end
                else
                    sym = sp
                end
                if sym then gr.sym_prev = { mid - sym / 2, mid + sym / 2 } end
            end
        end
        gr.sym = (sym ~= nil)
        if sym then gr.mx_off = nil end                   -- 回到对称：偏移只在单动段用，对称段按相对位移重算
        -- tl_ov_pin='px'：抓哪端，另一端就钉在抓起那一刻的像素上（Pr 实测口径），时间随之微调
        local pinpx = TL.bar_solve_px and feel ~= 'pr' and tostring(o.tl_ov_pin or 'px') == 'px' and gr.l0 and gr.r0
        -- Pr 口径：缩小只允许让播放头朝中点靠近。若抓的这一端会让播放头远离中点（上面判的 illegal），
        -- 就换成“抓另一端、鼠标位置镜像到区间另一侧”：被抓的那端钉住，另一端跟手移过来，
        -- 播放头随之逼近中点；到 p=0.5 后由上面的对称分支接管（两圆同时动）。
        local kind_eff, target_eff = gr.kind, target
        gr.trans = illegal
        if illegal and TL.bar_geom then
            kind_eff = (gr.kind == 'left') and 'right' or 'left'
            -- 归一化端点（0..1）。转嫁 = 另一端按“鼠标位移的反向”移动；基准取转嫁开始时
            -- 记下的 gr.l_ref/gr.r_ref 与 gr.mx_ref（不是抓起时的 gr.l0/gr.r0 与 gr.mx0）
            local mxn = (mx - g.x0) / math.max(1, g.rw)
            local m0n = ((gr.mx_ref or gr.mx0 or mx) - g.x0) / math.max(1, g.rw)
            local lref = gr.l_ref or gr.l0
            local rref = gr.r_ref or gr.r0
            if gr.kind == 'left' then
                target_eff = rref - (mxn - m0n)
            else
                target_eff = lref + (m0n - mxn)
            end
            target_eff = math.max(0, math.min(1, target_eff))
        end
        -- 从对称退回单动时沿用"鼠标 + 偏移"，否则切换那一帧端点会跳到鼠标的绝对位置
        if gr.mx_off and kind_eff == gr.kind then
            target_eff = math.max(-0.5, math.min(1.5, target_eff + gr.mx_off))
            -- 退同动那处的偏移只为"切模式那一帧不跳"，之后必须收敛到 0：它是个定值，
            -- 一直加下去鼠标拖到条尾时端点仍差一截 ⇒ 右圆停在 28.787 s 不再跟手（用户报的"锁死"）。
            -- 每帧减半，约 4 帧后 < 3 px，肉眼无感。转嫁那处的偏移是位移基准，不能动。
            if gr.mx_off_decay then
                gr.mx_off = (math.abs(gr.mx_off) < 0.002) and nil or gr.mx_off * 0.5
            end
        end
        local pa, pb
        local hold_frame = false
        if pinpx and (kind_eff == 'left' or kind_eff == 'right') then
            -- P4：反解的宽度下限必须与绘制侧**同源**（都走 w = u^p 与最小环心距）。
            -- 幂律下 u_min 恰好映射到 W_min，两个下限理论相等，取 max 只为数值兜底。
            local wmin = math.max(TL.ov_min_px() / math.max(1, g.rw),
                (minspan / math.max(1e-6, g.dur)) ^ TL.bar_pow(g.dur))
            local anchor = kind_eff == 'right' and gr.l0 or gr.r0
            -- P24（2026-12-26 修）：edge 必须由**当前锚点** anchor 决定，不能用抓起那一刻的
            -- gr.t0 / gr.t1 快照。anchor 在转模式时会重取当期像素（:3730、:3804），快照不会，
            -- 于是「快照贴边、anchor 已在中间」的帧仍走 :3518 的贴头快捷分支 ⇒ 左端一帧
            -- 从 382.8 / 327.0 / 1204.9 s 掉到 0（E1-2 #594/#882、E1-4 #339）。
            local edge = (anchor <= 1e-9) and 'head' or ((anchor >= 1 - 1e-9) and 'tail' or nil)
            -- P19（2026-12-26 修）：**被拖端本来就贴在边界上、鼠标还往轨道外拖** ⇒ 不解算，本帧
            -- 保持当前区间不动（交给 at_end → edge_pin → 6 px 取消）。以前越界的 target 会把
            -- w = b − a 拉大（:3499 只管 w>1 那一侧），再由 :3528 把 c 钳到 0/1 ⇒ 区间被截半/放大
            -- ⇒ 一帧瞬动（三-2左 0→0.698/0.941/1.409/0.975，四-2右 1799.059/1799.282/28.616/3608.974）。
            -- 只冻这一种；「拖到条外 = 要全片」的越界放大（锚点在 0/1、另一端还在条内）照旧。
            local eps_b = g.dur * 1e-4
            local drag_out = (kind_eff == 'left' and g.t0 <= eps_b and target_eff < 0)
                or (kind_eff == 'right' and g.t1 >= g.dur - eps_b and target_eff > 1)
            if drag_out then
                hold_frame = true
            else
                pa, pb = TL.bar_solve_px(g.dur, anchor, target_eff, kind_eff, wmin, edge)
            end

            -- P33-c（2026-12-27）：转嫁这一步若把 pn 跨过 0.5，就把宽度夹到「区间中心 = 播放头」的那一瞬
            -- （pn 恰为 0.5）。Pr 实测：极小跨度下一个 8 px 步会整段越过播放头（pn 直接变 nil ⇒ 永远进不了同动，
            -- 场景 57 卡死在 [0,250.877]）。夹到 w* 后下一帧 in_win 命中、sym_mid = tph ⇒ 无中心平移；
            -- 只有在 gr.trans 且 (pn−0.5) 与 (pn_after−0.5) 异号的那一帧生效，其余帧完全不变。
            if gr.trans and pa and pb and pn and tph and pb - pa > 1e-9 then
                local pn_after = (tph - pa) / (pb - pa)
                if (pn - 0.5) * (pn_after - 0.5) < 0 then
                    local ws, sp = TL.bar_w_for_center(g.dur, anchor, kind_eff, tph, wmin)
                    if ws and sp then pa, pb = tph - sp / 2, tph + sp / 2 end
                end
            end            -- 越界不再重解成贴边宽度：以前这里用抓起那一刻的 anchor 快照算跨度，
            -- 于是一碰到片头/片尾就冻在那个值上（1 h 素材实测左端倒退 703 s、之后鼠标怎么动都不变）。
            -- 现在原样交给 downstream 的 max(0,·)/min(dur,·) 钳制 —— 贴边后另一端继续跟手。
            -- 只剩「跨度不足最小跨度」这一种情况退回老分支。
            if pa and not (pb - pa >= minspan - 1e-9) then pa = nil end
            -- 触边取消见下方「实际落位」处（2026-11-08 重做：不能用 pa/pb，见那里的注释）
        end
        local placed_top = false
        if gr.sym_fall then
            -- P20：撞对称上限切单动的那一帧，落位到 hi_eff 对称极值（见 at_top 处的说明）。
            gr.sym_fall = nil
            gr.mx_prev, gr.pn_prev = mx, pn
            n0, n1 = gr.sym_top0 or n0, gr.sym_top1 or n1
            placed_top = true
        end
        if placed_top then
            -- 本帧已落位到 hi_eff
        elseif sym then
            -- 同动只有一个落位：以**时间中心** gr.sym_mid 对称（P13 修正，2026-11-08）。
            -- 幂律下「两端像素对称」与「区间中心不动」不能兼得，这里取后者 —— Pr 的轴心语义
            -- 就是区间中心，像素对称只是它线性映射的副产品。撞边时 sym 沿用上一帧 ⇒ 整段停住。
            local mid = gr.sym_mid or tph
            n0, n1 = mid - sym / 2, mid + sym / 2
        elseif hold_frame or trans_pending then
            n0, n1 = g.t0, g.t1
        elseif pa then
            n0, n1 = math.max(0, pa), math.min(g.dur, pb)
        elseif gr.kind == 'left' then
            local e = TL.bar_solve(g.dur, gr.t1, target, 'left')
            if inr and feel == 'pr' then
                n0, n1 = tl_place(span0 - (e - gr.t0), 'left')
            else
                n0 = math.max(0, math.min(e, gr.t1 - minspan))
                n1 = gr.t1
                if inr and n0 > tph then n0 = math.max(0, math.min(tph, n1 - minspan)) end   -- 别让播放头掉出区间
            end
        elseif gr.kind == 'right' then
            local e = TL.bar_solve(g.dur, gr.t0, target, 'right')
            if inr and feel == 'pr' then
                n0, n1 = tl_place(span0 - (gr.t1 - e), 'right')
            else
                n1 = math.min(g.dur, math.max(e, gr.t0 + minspan))
                n0 = gr.t0
                if inr and n1 < tph then n1 = math.min(g.dur, math.max(tph, gr.t0 + minspan)) end
            end
        else
            local k = TL.bar_k(math.max(0, math.min(1, (gr.t1 - gr.t0) / math.max(1e-6, g.dur))), g.dur)
            local x0m = ((gr.mx0 or mx) - g.x0) / math.max(1, g.rw)
            local half = (gr.t1 - gr.t0) / 2
            local mid = (((gr.t0 + gr.t1) / 2) / g.dur + (target - x0m) / k) * g.dur
            n0, n1 = mid - half, mid + half
            if n0 < 0 then n1, n0 = n1 - n0, 0 end
            if n1 > g.dur then n0, n1 = n0 - (n1 - g.dur), g.dur end
        end
        -- 触边取消（2026-11-08 重做）：判据必须用**实际落位** n0/n1，不能用 bar_solve_px 解出的 pa/pb。
        -- 同动段落位是 mid ± sym/2，pa/pb 只代表「若按单动解会落哪」：鼠标拖出条外时 target < 0，
        -- w = anchor − target 反而变大 ⇒ pa 迅速变负，于是左端还剩 179 s 就被当成「顶到端点」并 TL.drop
        -- （用户复测：鼠标 x=108 已出轨道左端，pa=-8.03，真实左端 179.74 s）。
        -- 判据只用**被抓的那一端**：同动撞上限时贴边的是另一端，那种情况走「转单动」，不能取消。
        -- P18（2026-12-26 修）：判据用**这一帧实际按哪一端解算**（kind_eff）。转嫁后被抓的
        -- 是另一端，用原始 gr.kind 会让全片起手的第一帧就 at_end 成立 ⇒ edge_pin 冻结，
        -- 且 out_px 方向反了 ⇒ 恒为负 ⇒ 永不取消（五组 15 条冻结）。
        local at_end = (kind_eff == 'right' and n1 >= g.dur - 1e-9)
            or (kind_eff == 'left' and n0 <= 1e-9)
        if at_end then
            -- P18 附：贴住的是哪一端也要记（kind_eff 会在转嫁进出时翻面）。翻面后旧 pin 的
            -- edge_mx 方向是反的，拿它算外推会把「刚往内拖的 8 px」当成外推 ⇒ 误取消
            -- （探针场景 48：首帧 ke=right 钉住，第二帧 ke=left 且 n0=0 ⇒ out_px=8 ⇒ 立刻 drop）。
            if gr.edge_pin and gr.edge_side == kind_eff then
                -- 触边后整段冻结：鼠标继续外推不再改可见范围（与同动撞上限「整段停住」同构），
                -- 否则触边那一帧还会因为反解换分支而回缩几秒（实测右端从 597.266 退回 592.111）。
                n0, n1 = gr.edge_n0, gr.edge_n1
                -- 容差按**位移**算，而不是「比上一帧更往外」：后者的容差恰好一帧，鼠标快拖时
                -- 一帧 8~20 px 会直接跳过「顶住」这段手感（用户上机就是这个观感）。
                local out_px = ((kind_eff == 'right') and (mx - (gr.edge_mx or mx)))
                    or ((gr.edge_mx or mx) - mx)
                if out_px >= (tonumber(o.tl_edge_tol) or 6) then edge_out = true end
            else
                gr.edge_pin, gr.edge_n0, gr.edge_n1, gr.edge_mx, gr.edge_side = true, n0, n1, mx, kind_eff
            end
        elseif gr.edge_pin then
            gr.edge_pin, gr.edge_n0, gr.edge_n1, gr.edge_mx, gr.edge_side = nil, nil, nil, nil, nil
        end
        if edge_out then
            -- 取证：取消那一帧把鼠标位置与落位都打出来（正常帧的日志不会走到这里）
            if dbg ~= 'off' then
                local s = string.format('tlgrab EDGE_OUT k=%s mx=%.1f tg=%.4f pa=%s pb=%s n=%.3f,%.3f rw=%.1f dur=%.3f',
                    tostring(gr.kind), mx, target,
                    pa and string.format('%.3f', pa) or 'nil', pb and string.format('%.3f', pb) or 'nil',
                    n0, n1, g.rw or 0, g.dur or 0)
                if dbg == 'file' and TL.dbg_file then
                    TL.dbg_file:write(s .. '\n'); TL.dbg_file:flush()
                else
                    mp.msg.info(s)
                end
            end
            gr.mx_prev, gr.pn_prev = mx, pn
            TL.drop('触边外拖')
            return
        end
        -- 取证：每帧一行，关键判定全带上（tl_dbg=log 走 mpv 日志 / file 追加到 home 下 txt）
        if dbg ~= 'off' then
            local s = string.format(
                'tlgrab k=%s ke=%s tr=%s sym=%s sr=%s blk=%s inr=%s pn=%s mx=%.1f tg=%.4f te=%.4f l0=%s r0=%s mxo=%s pa=%s pb=%s n=%.3f,%.3f',
                tostring(gr.kind), tostring(kind_eff), tostring(gr.trans), tostring(sym ~= nil), tostring(gr.sym_ready),
                tostring(gr.sym_block), tostring(inr), pn and string.format('%.4f', pn) or 'nil', mx, target, target_eff,
                gr.l0 and string.format('%.4f', gr.l0) or 'nil', gr.r0 and string.format('%.4f', gr.r0) or 'nil',
                gr.mx_off and string.format('%.4f', gr.mx_off) or 'nil',
                pa and string.format('%.3f', pa) or 'nil', pb and string.format('%.3f', pb) or 'nil', n0, n1)
            if dbg == 'file' and TL.dbg_file then
                TL.dbg_file:write(s .. '\n'); TL.dbg_file:flush()
            else
                mp.msg.info(s)
            end
        end
    else
        local at = tl_ov_time(g, mx, gr.kind)
        if gr.kind == 'left' then
            n0 = math.max(0, math.min(at, gr.t1 - minspan))        -- 左圆跟鼠标，右端不动
            n1 = gr.t1
        elseif gr.kind == 'right' then
            n1 = math.min(g.dur, math.max(at, gr.t0 + minspan))    -- 右圆跟鼠标，左端不动
            n0 = gr.t0
        else
            local d = at - gr.base                                 -- 整段平移：相对抓起那一刻的位移
            n0, n1 = gr.t0 + d, gr.t1 + d
            if n0 < 0 then n1, n0 = n1 - n0, 0 end
            if n1 > g.dur then n0, n1 = n0 - (n1 - g.dur), g.dur end
        end
    end
    gr.mx_prev = mx                                            -- 供下一帧判“往哪边拖”
    gr.pn_prev = pn                                            -- 供下一帧判“有没有跨过 p=0.5”
    local c0, c1 = TL.t0 or 0, TL.t1 or g.dur                  -- 没变就别重绘（鼠标一动会来很多次）
    if math.abs(c0 - n0) < 1e-6 and math.abs(c1 - n1) < 1e-6 then return end
    tl_set_range(n0, n1, gr.kind == 'left' and '抓取左端' or (gr.kind == 'right' and '抓取右端' or '抓取平移'))
end

mp.observe_property('mouse-pos', 'native', function(_, p)
    if TL.grab and p and p.x and TL.geo then tl_grab_move(TL.geo, p.x) end
end)
mp.add_key_binding('ESC', 'tl-grab-cancel', function()
    -- 第 9 条 r48：面板拖动中也吃 ESC —— 取消拖动并把位置还原，不吃掉 mpv 的退出全屏
    if UI.panel_drag and UI.panel_grab_cancel() then return end
    if TL.grab then
        TL.abort('ESC')
    else
        mp.commandv('set', 'fullscreen', 'no')      -- ESC 在 mpv 里的默认行为，别被我们吃掉
    end
end)
mp.add_key_binding(nil, 'tl-drop', function() TL.drop('点击/按键') end)
-- 取证钩子：本机不能注入鼠标。tl-grab 指定抓哪端，tl-drag-n 按"概览条归一化位置 0..1"喂坐标
-- （归一化 ⇒ 探针不依赖窗口尺寸，--vo=null 无头也能跑）
mp.register_script_message('tl-grab', function(kind, u0)
    local g = TL.geo
    if not g then return end
    local gl0, gr0
    if (o.tl_ov_map or 'linear') == 'bar' and TL.bar_geom then gl0, gr0 = TL.bar_geom(g.t0, g.t1, g.dur) end
    local tph0 = tonumber(mp.get_property_number('time-pos'))
    local p00 = (tph0 and tph0 > g.t0 + 1e-9 and tph0 < g.t1 - 1e-9) and (tph0 - g.t0) / (g.t1 - g.t0) or nil
    -- u0 可选：模拟"鼠标压在哪一点抓起"。不给就按抓取端走（left→左圆、right→右圆、mid→中点），
    -- 和真机一样——鼠标本来就压在圆上；按中点算会让"鼠标位移方向"从第一帧就判错。
    local ux = tonumber(u0)
    if ux == nil then ux = (kind == 'left' and gl0) or (kind == 'right' and gr0) or 0.5 end
    local mx0 = g.x0 + math.max(0, math.min(1, ux)) * g.rw
    TL.grab = { kind = kind, t0 = g.t0, t1 = g.t1, base = tl_ov_time(g, mx0, kind, gl0, gr0), mx0 = mx0,
                l0 = gl0, r0 = gr0, tph = tph0, p0 = p00 }
    tl_grab_sections(true)
    if TL.dbg_file then
        TL.dbg_file:write(string.format('tlgrab BEGIN %s  k=%s dur=%.3f t0=%.3f t1=%.3f mx=%.1f script=1\n',
            os.date('%H:%M:%S'), kind, g.dur, g.t0, g.t1, mx0))
        TL.dbg_file:flush()
    end
    -- 抓起后立刻重绘：真机上鼠标按下必然伴随 mouse-pos 事件所以看不出来，
    -- 但在没有新输入时（取证钩子、暂停且鼠标不动）OSD 不会自己刷新，画面要等到下一次事件才变。
    if redraw_ui then redraw_ui() end
    msg.verbose('时间轴·抓起（取证）' .. tostring(kind))
end)
-- 取证开关：script-message tl-dbg log|file|off（file 写到 ~~/source-markers-dbg.log）
mp.register_script_message('tl-dbg', function(v)
    local mode = tostring(v or 'off')
    if mode ~= 'log' and mode ~= 'file' then mode = 'off' end
    o.tl_dbg = mode
    if mode == 'file' and not TL.dbg_file then
        local p = expand('~~home/source-markers-dbg.log')
        if is_absolute(p) then TL.dbg_file = io.open(p, 'a') end
    end
    if mode ~= 'file' and TL.dbg_file then TL.dbg_file:close(); TL.dbg_file = nil end
    msg.info('调试输出：' .. mode)
    -- 上机时没有终端可看，用 OSD 回显一下，不然按了键也不知道开没开
    mp.osd_message(mode == 'file' and '取证日志：开（拖动时逐帧记录）' or '取证日志：关', 2)
end)
-- 在日志里打一条分隔标记（分段跑探针时用）
mp.register_script_message('tl-dbg-mark', function(tag)
    local s = 'tlgrab ---- ' .. tostring(tag or '') .. ' ----'
    if o.tl_dbg == 'file' and TL.dbg_file then TL.dbg_file:write(s .. '\n'); TL.dbg_file:flush()
    else mp.msg.info(s) end
end)
-- 运行时开关：Ctrl+Alt+D 切换「逐帧取证日志」开关（写 ~~home/source-markers-dbg.log）。
-- 有了它就不必为了取证去改 mpv.conf —— 那个文件在 SHA256SUMS 里，改了就过不了校验。
mp.add_key_binding('ctrl+alt+d', 'sm-dbg-toggle', function()
    mp.commandv('script-message', 'tl-dbg', (tostring(o.tl_dbg or 'off') == 'file') and 'off' or 'file')
end)

mp.register_script_message('tl-drag-n', function(u)
    local g = TL.geo
    if TL.grab and g then tl_grab_move(g, g.x0 + math.max(0, math.min(1, tonumber(u) or 0.5)) * g.rw) end
end)
mp.register_script_message('tl-drag', function(x)
    if TL.grab and TL.geo then tl_grab_move(TL.geo, tonumber(x)) end
end)

-- P36（2026-12-28）：「重定可见范围起点 / 终点」的输入处理（时间码行两端点击 → 这里）。
--   钉住另一端：输入起点只动 t0（夹在 [0, t1 − 最小跨度]）；输入终点只动 t1（夹在 [t0 + 最小跨度, dur]）。
--   设完若播放头落在新范围外 ⇒ 把播放头挪进范围、离边 INSET_PX 像素（向中心靠）：
--     默认播放跟随 tl_play_follow='pr' 在暂停态会把「播放头在范围外」的范围拉回以播放头居中
--     （tl_follow_playhead），且 mpv 落帧取整可能让贴边的时间掉出范围 ⇒ 必须真站得住。
--   notify 必须写出：范围变了；若播放头动了要额外说明（不能光挪不说）。
TL.apply_visible_edge = function(side, v, why)
    local t0c, t1c, dur = tl_span()
    if not t0c or not dur or dur <= 0 then return end
    local fps = get_fps() or 25
    local vin = tonumber(v) or 0
    local vv = math.max(0, math.min(dur, vin))
    local minspan = tl_min_span()
    if minspan > dur then minspan = dur end
    local n0, n1 = t0c, t1c
    if side == 'left' then
        if vv > t1c - minspan then vv = t1c - minspan end
        if vv < 0 then vv = 0 end
        n0 = vv
    else
        if vv < t0c + minspan then vv = t0c + minspan end
        if vv > dur then vv = dur end
        n1 = vv
    end
    local clamped = math.abs(vv - vin) > 1e-6
    tl_set_range(n0, n1, why or ('输入可见范围' .. (side == 'left' and '起点' or '终点')))
    local a0, a1 = tl_span()
    if not a0 or not a1 then return end
    -- 播放头若不在新范围里：吸进来，并向中心靠 INSET_PX 像素（帧对齐后仍须在 [a0, a1] 内）
    local INSET_PX = 4
    local t = head_time()
    local st, moved = nil, false
    if t and (t < a0 - 1e-9 or t > a1 + 1e-9) then
        local rw = tonumber(TL.rw) or 0
        local inset = (rw > 1) and (INSET_PX * (a1 - a0) / rw) or 0
        -- 落点必须**严格在范围内**（不能停在 a0/a1 边上）：
        --   贴左边 → 帧号向上取整（下一帧起点），贴右边 → 向下取整（上一帧起点）
        --   ⇒ 至少比边往里 1 帧（30 fps = 33 ms）；再加 inset 像素，通常 ≥ 4 px。
        --   这样按下播放的瞬间不会因为播放头压线/落帧取整被跟随判成「播放头在范围外」而跳
        local fr, s1
        if t < a0 then
            fr = math.ceil((a0 + inset) * fps - 1e-6)
        else
            fr = math.floor((a1 - inset) * fps + 1e-6)
        end
        s1 = fr / fps
        if s1 < a0 - 1e-9 then fr = math.ceil(a0 * fps - 1e-6); s1 = fr / fps end
        if s1 > a1 + 1e-9 then fr = math.floor(a1 * fps + 1e-6); s1 = fr / fps end
        if s1 >= a0 - 1e-9 and s1 <= a1 + 1e-9 then
            mp.set_property_number('time-pos', s1)
            st, moved = s1, true
            render_timeline()
        end
    end
    local range_txt = string.format('%s ~ %s', to_timecode(a0, fps), to_timecode(a1, fps))
    local extra = ''
    if (a1 - a0) >= dur - 1e-9 then extra = '（整片）'
    elseif clamped then extra = '（已夹取）' end
    local who = (side == 'left') and '起点' or '终点'
    if moved then
        notify(string.format('可见范围%s → 范围 %s%s ｜ 播放头已移入可见范围 → %s',
            who, range_txt, extra, to_timecode(st, fps)))
    else
        notify(string.format('可见范围%s → 范围 %s%s', who, range_txt, extra))
    end
    log('时间轴·输入可见范围%s：输入 %.3f → 落 %.3f（夹取=%s）｜范围 %.3f~%.3f｜播放头%s',
        who, vin, vv, tostring(clamped), a0, a1, moved and ('移入→' .. string.format('%.3f', st)) or '未动')
end

-- ======================================================================
-- 2027-01-01：概览条「点暗段 = 翻一页」（Pr 实测口径见 docs\测量-Pr暗段点击-2027-01-01.md）
--   · 点可见范围块左右两侧的暗轨 → 向点击侧平移一页；不改跨度（W 不变）。
--   · 位移量只取决于当前缩放，与点击点在暗段哪儿无关；左右镜像；同档每次等量。
--   · 归一化位移 Δz ≈ 0.583·w^1.73（w = W/rw）；时间位移要过中心压缩 k=(1−w)/(1−u)：
--       Δc = Δz / k   （Pr 实测 n=3 −7378 帧 vs 模型 −7387；n=5 −1732 vs −1739）
--   · 撞片头/片尾时**截断到端点**（剩多少走多少）；已贴边再点 → 不动。
-- ======================================================================
local function tl_page(g, dir)
    local dur = (g and g.dur) or mp.get_property_number('duration')
    if not dur or dur <= 0 then return end
    local span = g.t1 - g.t0
    if span <= 0 then return end
    local u  = math.max(0, math.min(1, span / dur))
    local c  = ((g.t0 + g.t1) / 2) / dur
    local w  = u ^ TL.bar_pow(dur)
    local kk = TL.bar_k(u, dur)
    if not (kk and kk > 0) then return end
    -- 2027-01-01 方案 A（用户 m25241）：不再用只对 30 min 的拟合 0.583·w^1.73，改成跨片长统一规律
    --   Pr 实测（30 s / 30 min / 1 h）：从全片起第 n 次 '=' 后的一页位移 = (rw − W)/(2^n − 1)。
    --   mpv 没有档位序号 n ⇒ 用 n_eff = log2(dur/span) = −log2(u)（跨度每减半 = 一档），
    --   f = 1/(2^n_eff − 1)，归一化位移 dz = f·(1 − w)（等价 (rw−W)/(2^n_eff−1)）。
    local n_eff = -math.log(u) / math.log(2)
    if n_eff < 1 then n_eff = 1 end
    local f = 1 / (2 ^ n_eff - 1)
    local dz = f * (1 - w)
    local zc = 0.5 + (c - 0.5) * kk
    local znew = zc + (dir > 0 and dz or -dz)
    local zlo, zhi = w / 2, 1 - w / 2
    if zlo > zhi then zlo, zhi = 0.5, 0.5 end
    if znew < zlo then znew = zlo end
    if znew > zhi then znew = zhi end
    local cnew = 0.5 + (znew - 0.5) / kk
    local n0 = cnew * dur - span / 2
    local n1 = cnew * dur + span / 2
    if n0 < 0 then n0, n1 = 0, span end
    if n1 > dur then n0, n1 = dur - span, dur end
    if math.abs(n0 - g.t0) < 1e-6 then
        msg.verbose(string.format('时间轴·翻页(%s)：已贴端点，不动（%.3f ~ %.3f）',
            dir < 0 and '左' or '右', g.t0, g.t1))
        return
    end
    msg.verbose(string.format('时间轴·翻页(%s)：Δz=%.5f（w=%.4f, k=%.4f）→ 范围 %.3f ~ %.3f（原 %.3f ~ %.3f）',
        dir < 0 and '左' or '右', dz, w, kk, n0, n1, g.t0, g.t1))
    tl_set_range(n0, n1, dir < 0 and '概览条翻页(左)' or '概览条翻页(右)')
end
local function tl_click(fx, fy, forced_dbl)
    local g = TL.geo
    if not g then return end
    local mx, my = fx, fy
    if not mx then
        local p = mp.get_property_native('mouse-pos')
        if not (p and p.x) then return end
        mx, my = p.x, p.y
    end
    local now = mp.get_time()
    -- P37（用户 m24307）：双击阈值 —— 时间 0.40 → 0.30 s（典型双击间隔 ≈150 ms，阈值取约 2×；仍严于 Pr ≈0.475）；
    -- 空间 14 → 2 px（Pr 实测 ±1，放宽 1 px）。两处共享同一判定（盾形双击进编辑 / 概览条双击回整片）
    local dbl_s  = tonumber(o.tl_dbl_s) or 0.30
    local dbl_px = tonumber(o.tl_dbl_px) or 2
    local dbl = forced_dbl or ((now - TL_LAST.t < dbl_s) and math.abs(mx - TL_LAST.x) <= dbl_px)
    local prev_mk = TL_LAST.mk                         -- P37：上一击命中的标记（双击要同一盾形）
    TL_LAST.t, TL_LAST.x = (dbl and -10 or now), mx     -- 真双击事件来了就把计时器清零，别触发两次
    TL_LAST.mk = nil
    -- 双击回整片只认**横轴**（概览条两环之间那段）：用户 m24353 / Pr 口径 —— 环上、轨道暗段上双击无效。
    -- x 判据用与 tl_grab_start 判环**同一个半径** hitr（tl_hit_px 或 cr+2）⇒「点环=抓环」与「双击=回整片」两块命中区互斥。
    -- 最小跨度时也不放宽（用户 m24353 明确）。
    -- 这里**不要求"第一下已经抓起"**：第一下若没抓起（命中判空、落点取整到条外一点），
    -- 第二轮仍带着 dbl=true 走到这里，照样回整片（用户 m04848 报的"双击失效"）。
    local hitr_ov = tonumber(o.tl_hit_px) or 0
    if hitr_ov <= 0 then hitr_ov = (g.cr or 4) + 2 end
    -- P39 修（用户 2027-01-01 报：横轴的触发 y 高度范围明显大于它本身的高度）：
    -- 旧判据是「y > min(rl_y+1, y_ov−cr−2)」，实际从基线上一档一直算到鼠标区底（≈21 px），
    -- 而轨道 + 环只有 2×ov_r（720p 下 10 px）。改为只按「轨道/环的上下沿 ±1 px」判。
    local ovr = g.ov_r or g.cr or 4
    local ov_mid_y = g.ov_mid or (g.y_ov + math.floor((g.h_ov or 0) / 2))
    local ov_top, ov_bot = ov_mid_y - ovr - 1, ov_mid_y + ovr + 1
    local on_ov = my and my >= ov_top and my <= ov_bot
                  and mx > g.wx0 + hitr_ov and mx < g.wx1 - hitr_ov
    if dbl and on_ov then
        if TL.grab then TL.drop('双击') end
        tl_reset('双击横轴')
        return
    end
    if TL.grab then                     -- 抓手进行中点时间轴 = 放下
        TL.drop('点击')
        return
    end

    local function seek_frame(tt, why)
        local fr = math.floor(tt * g.fps + 1e-6)         -- 与"吸帧"同一口径：跳到帧起点
        if fr < 0 then fr = 0 end
        -- P25（2026-12-26 修 + 同日补）：末帧帧号 = **总帧数 − 1**（容器时长 = 总帧数 / fps）。
        -- 原写法 floor(dur·fps) 在 dur 恰为整帧数时拿到的是「总帧数」而不是「末帧帧号」：
        --   30 s @30fps      dur·fps = 900.000   → fmax 900（实际末帧 899，st=30.000 落不到帧）
        --   60 min @23.976025 dur·fps = 86554.002 → fmax 86554（实际末帧 86553，st=3610.023 落不到帧）
        -- ⇒ mpv 回落到末帧（29.9667 / 3609.9814），左上角自带时间从 00:00:30 跳到 00:00:29、
        --   01:00:10 跳到 01:00:09（用户 2026-12-26 复测：只点刻度条最右端才见，30 s 素材更明显）。
        local fmax = math.floor(g.dur * g.fps + 0.5) - 1   -- 末帧帧号 = round(dur·fps) − 1
        if fmax < 0 then fmax = 0 end
        if fmax / g.fps >= g.dur - 1e-9 then fmax = fmax - 1 end   -- 保险：帧起点必须 < dur
        if fr > fmax then fr = fmax end
        local st = fr / g.fps
        if st > g.dur then st = g.dur end
        mp.set_property_number('time-pos', st)
        local tc0 = os.clock()
        render_timeline()                        -- 立刻重绘，不等 time-pos 观察者（否则最坏多等一个节流周期）
        msg.verbose(string.format('时间轴·%s → %.3f（帧 %d）｜重绘 %.1f ms', why, st, fr, (os.clock() - tc0) * 1000))
    end

    -- ① 时间码行（P36）：左 = 可见范围起点（输入重定）· 中 = 播放头时间戳（输入 → goto）· 右 = 可见范围终点（输入重定）
    if my >= g.y_tc - 2 and my <= g.y_tc + g.h_tc + 2 then
        local zone
        if mx <= g.x0 + g.w_l + 4 then zone = 'left'
        elseif mx >= (g.x_r or (g.x1 - g.w_r)) - 4 then zone = 'right'
        elseif g.c_x and mx >= g.c_x - 4 and mx <= g.c_x + g.c_w + 4 then zone = 'mid' end
        if zone == 'mid' then
            local def = to_timecode(head_time() or 0, g.fps)
            msg.verbose(string.format('时间轴·打开时间码输入框（播放头 %s）', def))
            ask_text('跳到时间码（Pr 式：2200 = 22s0f；也认 00:00:22:00 / 22.5）', def, function(str)
                if not str then return end                     -- ESC 关掉输入框 = 不改
                local v = TL.parse_tc(str, g.fps)
                if v == nil then notify('时间码看不懂：' .. str) return end
                seek_frame(v, '输入播放头时间码')
            end)
        elseif zone then
            local side = zone
            local def = to_timecode(side == 'left' and g.t0 or g.t1, g.fps)
            msg.verbose(string.format('时间轴·打开可见范围%s输入框（%s）',
                side == 'left' and '起点' or '终点', def))
            local prompt = (side == 'left' and '输入可见范围起点' or '输入可见范围终点')
                .. '（Pr 式：2200 = 22s0f；也认 00:00:22:00 / 22.5）'
            ask_text(prompt, def, function(str)
                if not str then return end
                local v = TL.parse_tc(str, g.fps)
                if v == nil then notify('时间码看不懂：' .. str) return end
                TL.apply_visible_edge(side, v)
            end)
        end
        return
    end

    -- ② 刻度带：单击跳到该处（吸到帧头），双击回整片
    --    下界要停在"概览圆的顶上"：圆中心在概览行，半径 6 px，圆的上半截在基线以下、
    --    却仍 <= rl_y+1，于是点圆的上 1/3 会被这里当成"点刻度带"直接跳走 —— 圆看着缺一块点不中。
    -- 双击回整片只在概览条上（用户 m03995：以前整条时间轴都能触发，容易误触）
    if my >= g.y_lab - 2 and my < ov_top then
        -- P37（2027-01-01）：先看是否点中标记盾形（只认盾形本体；盾形下方的刻度带仍走普通 seek）
        --   · 单击盾形 → 选中该标记（竖线满不透明、其他盾形降一档、浮最上层）+ 帧精确跳转
        --   · 双击同一盾形 → 进编辑态（UI.mode 未开时静默开）
        --   · 点刻度带空白 → 退出选中 + 普通 seek
        --   · 点另一个标记 → 选中转移
        local mk = nil
        if UI.marker_shield_hit then mk = UI.marker_shield_hit(mx, my) end
        if mk then
            if dbl and prev_mk == mk and UI.tl_marker_dbl then
                UI.tl_marker_dbl(mk)
                return
            end
            TL_LAST.mk = mk
            if UI.tl_marker_select then UI.tl_marker_select(mk) end
            seek_frame(mk.t, '点击标记盾形')
            return
        end
        if UI.tl_marker_clear then UI.tl_marker_clear() end
        seek_frame(g.t0 + (mx - g.x0) / math.max(1, g.rw) * g.span, '点击刻度带')
        return
    end

    -- ③ 概览条（基线下方）：抓起 / 放下 / 点暗段翻页。上界与 ② 的下界对齐；上下沿 = 轨道/环的真实高度 ±1 px
    if my >= ov_top and my <= ov_bot then
        if TL.grab then
            msg.verbose('时间轴·放下（' .. TL.grab.kind .. '）')
            TL.grab = nil
            render_timeline()

        else
            -- 2027-01-01（Pr 实测）：点「暗段」（可见范围块左右两侧的空轨）= 向该侧翻一页。
            -- 判据与 tl_grab_start 判环同一个半径 hitr ⇒ 环上仍走抓起、卡不到暗段。
            local hitr = tonumber(o.tl_hit_px) or 0
            if hitr <= 0 then hitr = (g.cr or 4) + 2 end
            if mx < g.wx0 - hitr or mx > g.wx1 + hitr then
                tl_page(g, (mx < g.wx0) and -1 or 1)
                return
            end
            tl_grab_start(g, mx)
        end
        return
    end
end

-- mbtn_left_dbl 也绑进我们这块区域：mpv 默认"双击 = 切全屏"，不挡掉的话双击回整片会顺带切全屏（用户实测）
mp.commandv('define-section', TL_SEC,
    'mbtn_left script-binding ' .. BIND_PREFIX .. 'tl-click\n' ..
    'mbtn_left_dbl script-binding ' .. BIND_PREFIX .. 'tl-dbl', 'force')
-- 抓手期间的两个"逃生门"（只在抓取中 enable）
mp.commandv('define-section', TL_ANY, 'mbtn_left script-binding ' .. BIND_PREFIX .. 'tl-drop', 'force')
mp.commandv('define-section', TL_KEYSEC,
    'SPACE script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'ENTER script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'LEFT script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'RIGHT script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'UP script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'DOWN script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'PGUP script-binding ' .. BIND_PREFIX .. 'tl-drop\n' ..
    'PGDWN script-binding ' .. BIND_PREFIX .. 'tl-drop', 'force')
mp.add_key_binding(nil, 'tl-click', tl_click)
-- 双击：mpv 默认"双击 = 切全屏"。上次试的"用脚本绑定盖住它"你复验仍然切全屏（脚本 section 盖不住
-- mbtn_left_dbl 的默认绑定）⇒ 改成直接改 default section 那条：双击不再切全屏，**全屏改按 F11**（mpv 自带的 `f` 也还在）。
-- "双击回整片"由 tl-click 里的计时判定负责（两次单击 ≤0.40s），不依赖 mbtn_left_dbl。
mp.commandv('keybind', 'MBTN_LEFT_DBL', 'ignore')
mp.add_key_binding('F11', 'tl-fullscreen', function() mp.commandv('cycle', 'fullscreen') end)
mp.add_key_binding('MBTN_LEFT_DBL', 'tl-dbl', function()      -- 兜底：万一哪台机器还能收到，只负责结束抓取
    if TL.grab then TL.drop('双击') end
end)
-- 自动化取证钩子：tl-hit 用给定坐标走一遍点击（本机不能注入鼠标）；tl-goto 直接按时间码跳
mp.register_script_message('tl-hit', function(x, y)
    tl_click(tonumber(x), tonumber(y))
end)

-- P36 外观调参钩子：tl-tc-tune <mid_dx> <right_dx> —— 中点时间戳 / 右端时间码的 x 偏移（px，正 = 右移；不给 = 不改）
-- 给 tools\时间码调参.ps1（滑块）用：拖动即调用 → 立刻 render_timeline() 反馈到 mpv 窗口，并写一行日志（含落的绝对 x）
mp.register_script_message('tl-tc-tune', function(a, b)
    local m, r = tonumber(a), tonumber(b)
    if m then o.tl_tc_mid_dx = math.floor(m) end
    if r then o.tl_tc_right_dx = math.floor(r) end
    render_timeline()
    local g = TL.geo
    log('时间轴·时间码调参：mid_dx=%d right_dx=%d ｜ 中点 x=%s 右端 x=%s',
        math.floor(tonumber(o.tl_tc_mid_dx) or 0), math.floor(tonumber(o.tl_tc_right_dx) or 0),
        (g and g.c_x) and tostring(g.c_x) or '—', (g and g.x_r) and tostring(g.x_r) or '—')
end)
mp.register_script_message('tl-goto', function(str)
    local g = TL.geo
    if not g then return end
    local v = TL.parse_tc(str, g.fps)
    if v == nil then msg.verbose('时间轴·时间码看不懂：' .. tostring(str)) return end
    local fr = math.floor(v * g.fps + 1e-6)
    mp.set_property_number('time-pos', fr / g.fps)
    msg.verbose(string.format('时间轴·输入 %s → %.3f（帧 %d）', str, fr / g.fps, fr))
end)

-- 自动化取证：tl-wheel-at x y dir —— 用给定坐标走一遍滚轮（本机不能注入鼠标）
mp.register_script_message('tl-wheel-at', function(x, y, dir, mod)
    TL_WHEEL_POS = { x = tonumber(x), y = tonumber(y) }
    local d = tonumber(dir) or 1
    local m = tostring(mod or ''):lower()
    -- P3：第 4 个参数给出修饰键就走去修饰键那条路（ctl 键位本身不能离线注入，只能这样取证）
    local ok, err = pcall(function()
        if m == 'ctrl' or m == 'shift' then tl_wheel_mod(d, m) else tl_wheel(d) end
    end)
    TL_WHEEL_POS = nil
    if not ok then log('时间轴·滚轮取证失败：%s', tostring(err)) end
end)

-- 调参钩子（运行时立即生效，不用重启；想长期保留就写进 source-markers.conf）：
--   tl-steps 1.003,1.001,1.01 ｜ tl-anchor pr|head [拉力] ｜ tl-ov linear|sqrt
mp.register_script_message('tl-steps', function(str)
    local a, b, c = tostring(str or ''):match('([%d%.]+)%s*,%s*([%d%.]+)%s*,%s*([%d%.]+)')
    if a and b and c then
        TL_STEP.plain, TL_STEP.ctrl, TL_STEP.shift = tonumber(a), tonumber(b), tonumber(c)
        log('时间轴·滚轮步长 → %s / %s / %s', tostring(TL_STEP.plain), tostring(TL_STEP.ctrl),
            tostring(TL_STEP.shift))
    end
end)
mp.register_script_message('tl-anchor', function(mode, pull)
    local m = tostring(mode)
    o.tl_zoom_anchor = (m == 'center' or m == 'pr' or m == 'snap') and m or 'head'
    if tonumber(pull) then o.tl_zoom_pull = tonumber(pull) end
    log('时间轴·缩放锚点 → %s（拉力 %s）', tostring(o.tl_zoom_anchor), tostring(o.tl_zoom_pull))
end)
mp.register_script_message('tl-ov', function(mode, p)
    local m = tostring(mode)
    if m == 'linear' or m == 'sqrt' or m == 'pow' or m == 'bar' then o.tl_ov_map = m end
    if tonumber(p) then o.tl_ov_pow = tonumber(p) end
    log('时间轴·概览映射 → %s（pow 指数 %s）', tostring(o.tl_ov_map), tostring(o.tl_ov_pow))
    render_timeline()
end)
-- 自动化取证：tl-follow off|pr|page|center [时间] [1=当作播放中] —— 切模式 → 跳时间 → 走一遍跟随判定
mp.register_script_message('tl-follow', function(mode, t, playing)
    local m = tostring(mode or '')
    if m == 'off' or m == 'pr' or m == 'page' or m == 'center' then o.tl_play_follow = m end
    if tonumber(t) then mp.set_property_number('time-pos', tonumber(t)) end
    log('时间轴·跟随模式 → %s（样本 %s，播放中=%s）', tostring(o.tl_play_follow), tostring(t), tostring(playing))
    tl_play_follow_check('取证', playing == '1')
end)

-- 每次重绘摆好可点区域；时间轴隐藏时清空（与 bar_sections_off 同一套做法）
TL.place = function(g)
    TL.geo = g
    if g then
        -- 可点区域要从画布左右各扩出一个圆的半径：区间贴片头/片尾时圆有一半落在画布外，
        -- 以前只扩 2 px，圆外侧那一半点不到（用户实测"超出轨道深色条的圆的部分点不了"）。
        local crv = g.cr or 4
        -- r47：与 tl_grab_start 同一个口径（视觉半径），两处不一致会出现"判定允许但事件到不了"
        local hitr = tonumber(o.tl_hit_px) or 0
        if hitr <= 0 then hitr = crv + 2 end
        -- 第 3 参写"右边界"而不是"宽度"：mpv 的 set_mouse_area 各版本对这两者理解不一，
        -- 传 x + 宽 时两种理解都能覆盖到全宽（宽度理解 → 更宽、被窗口裁掉；边界理解 → 正好）。
        -- 之前传"宽度"导致右侧只覆盖到 x0+宽 处，右圆右侧 30 px 内点不到（用户实测）。
        -- 左右各留 hitr + 4：贴边那个圆有一半落在画布外，可点区域要把它包进来。
        local pad = hitr + 4
        local xa = math.max(0, g.x0 - pad)
        mp.set_mouse_area(xa, g.y_tc - 2, xa + g.rw + 2 * pad, g.y_ov + g.h_ov + 2, TL_SEC)
        mp.commandv('enable-section', TL_SEC)
    else
        mp.set_mouse_area(0, 0, 0, 0, TL_SEC)
        mp.commandv('disable-section', TL_SEC)
        if UI.tip_reset then UI.tip_reset() end     -- P37：时间轴藏了，tooltip 也收掉
    end
end

-- 对外接口：第 9 条 r46 的点击/拖动（下一小步）与自动化测试都从这里调用
TL.zoom, TL.pan, TL.reset = tl_zoom, tl_pan, tl_reset
TL.set_range, TL.min_span, TL.clamp_range = tl_set_range, tl_min_span, tl_clamp_range
TL.follow = tl_play_follow_check
TL.ACTIONS = TL_ACTIONS
TL.STEP = TL_STEP
TL.click = tl_click        -- P37：取证钩子 tl-hit-at 要走同一个点击分派（tl_click 是 tl_init 里的 local）
end
tl_init()


-- ======================================================================
-- P37（2027-01-01）标记 hover tooltip —— 规格（Pr 实测，用户 m23726）
--   · 悬停盾形 → 指针旁 tooltip：第一行 = 正文（comment），第二行 = 时间戳（to_timecode）
--   · 正文为空 → 只显示时间戳一行
--   · 有出现延迟：按 Windows MouseHoverTime（本机 400 ms）
--   · 悬停不改盾形外观（无高亮）；与选中态独立
--   · 只认盾形本体（上 62% 整宽矩形 + 下 38% 收窄到尖端）；盾形下方刻度带不算
--   参考截图：docs\R60问题附图（Pr 原样：白底深字小盒，贴在指针旁）
-- ======================================================================
UI.tip = { hover = nil, since = 0, token = nil, on = false, mx = 0, my = 0 }
UI.TIP_DELAY = 0.40

-- 盾形命中：返回 标记, 盾形中心 x（找不到 → nil）。
-- 重叠：取 |mx − cx| 最近；等距取时间较晚的那条（Pr 口径，与点击共用）。
UI.marker_shield_hit = function(mx, my)
    local g = TL.geo
    if not g or not g.mh or not g.mw_mk or not my then return nil end
    -- P39 修：吸帧态下标记画在帧头（见 render_timeline ④）⇒ 命中也要按帧头算，否则「看到的」和「点到的」错位
    local function mk_cx(t)
        local tt = t
        if g.snap then tt = (frame_of(t, g.fps) or 0) / (g.fps or 25) end
        local x = g.x0 + (tt - g.t0) / math.max(1e-9, g.span) * g.rw
        if x < g.x0 then x = g.x0 elseif x > g.x1 then x = g.x1 end
        return math.floor(x) + 0.5
    end
    local band = g.band or g.tick_h2
    local top = g.rl_y - band - g.mh
    local bot = g.rl_y - band
    if my < top - 0.5 or my > bot + 0.5 then return nil end
    local h, w = g.mh, g.mw_mk
    local u = (my - top) / math.max(1, h)
    local halfw
    if u <= 0.62 then halfw = w * 0.5
    else halfw = w * 0.5 * math.max(0, 1 - (u - 0.62) / 0.38) end
    -- P37：选中者浮最上层 —— 点在它的盾形内就归它（不再和别的比距离）
    local sel = UI.tl_sel
    if sel then
        for _, mk in ipairs(S.markers) do
            if mk == sel and mk.t >= g.t0 - 1e-9 and mk.t <= g.t1 + 1e-9 then
                local cx = mk_cx(mk.t)
                if math.abs(mx - cx) <= halfw + 0.75 then return mk, cx end
            end
        end
    end
    local best, bestd, bestx
    for _, mk in ipairs(S.markers) do
        if mk.t >= g.t0 - 1e-9 and mk.t <= g.t1 + 1e-9 then
            local cx = mk_cx(mk.t)
            local d = math.abs(mx - cx)
            if d <= halfw + 0.75 then
                if (not bestd) or d < bestd - 1e-9 or (math.abs(d - bestd) <= 1e-9 and mk.t > best.t) then
                    best, bestd, bestx = mk, d, cx
                end
            end
        end
    end
    return best, bestx
end

UI.tip_hide = function()
    if not UI.overlay_tip then return end
    if UI.tip.on then
        local w, h = osd_size()
        set_overlay(UI.overlay_tip, nil, w, h)
        UI.tip.on = false
    end
end

UI.tip_reset = function()
    UI.tip.hover = nil
    UI.tip.token = nil
    UI.tip_hide()
end
SM_TIP_RESET = UI.tip_reset     -- 供前面的 ask_text 调用（那里还看不到 local UI）

-- 画 tooltip：白底深字（同 Pr 截图的样子），位置跟鼠标指针（右下偏移，贴边翻转）
UI.tip_draw = function(mk, mx, my)
    local w, h = osd_size()
    local g = TL.geo
    local fps = (g and g.fps) or get_fps() or 25
    -- 用户 m23929：字号再小一档、字体周围空白收紧（原：size=tc_sz 18、padX=0.7s、padY=0.35s、lh=1.3s → 白盒 112×58）
    local base_sz = (g and g.tc_sz) or 18
    local size = math.max(11, math.floor(base_sz * 0.78))
    local txt = {}
    local cm = trim(tostring(mk.comment or ''))
    if cm ~= '' then txt[#txt + 1] = cm end
    txt[#txt + 1] = to_timecode(mk.t, fps)
    -- 用户 m23929 二轮：留白再收紧（14 号字：padX 6→4、padY 2→1、行高 17→15）
    local padX = math.max(2, math.floor(size * 0.3))
    local padY = math.max(1, math.floor(size * 0.1))
    local lh = math.floor(size * 1.1)
    local maxw = 0
    for _, t in ipairs(txt) do
        local tw = math.ceil(UI.badge_text_px(t, size))
        if tw > maxw then maxw = tw end
    end
    local bw = maxw + padX * 2
    local bh = #txt * lh + padY * 2
    local gap = math.floor(size * 0.7)
    local x, y = mx + gap, my + gap
    if x + bw > w - 4 then x = mx - bw - gap end
    if y + bh > h - 4 then y = my - bh - gap end
    if x < 4 then x = 4 end
    if y < 4 then y = 4 end
    local out = {}
    out[#out + 1] = rect_line(x, y, bw, bh, '&HFFFFFF&', '00')
    for i, t in ipairs(txt) do
        out[#out + 1] = text_line(x + padX, y + padY + (i - 1) * lh, size, '&H262626&', t, nil, '&HFFFFFF&', 0)
    end
    set_overlay(UI.overlay_tip, out, w, h)
    UI.tip.on = true
    msg.verbose(string.format('tip_draw mk.t=%.3f comment=%s size=%d bw=%d bh=%d at %d,%d', mk.t, tostring(mk.comment), size, bw, bh, x, y))
end

UI.tip_update = function(mx, my)
    local tip = UI.tip
    tip.mx, tip.my = mx, my
    local g = TL.geo
    local mk = nil
    if g and not TL.grab and not UI_INPUT_HIDDEN then
        mk = UI.marker_shield_hit(mx, my)
    end
    if not mk then
        if tip.hover then tip.hover = nil; tip.token = nil end
        UI.tip_hide()
        return
    end
    if tip.hover ~= mk then
        tip.hover = mk
        tip.since = mp.get_time()
        tip.token = {}
        UI.tip_hide()
        local token = tip.token
        mp.add_timeout(UI.TIP_DELAY, function()
            if tip.token ~= token or tip.hover ~= mk then return end
            if UI_INPUT_HIDDEN or TL.grab or not TL.geo then return end
            UI.tip_draw(mk, tip.mx, tip.my)
        end)
        return
    end
    if tip.on then UI.tip_draw(mk, tip.mx, tip.my) end
end

-- 自动化取证钩子：tl-hover x y（直接喂鼠标坐标）/ tl-hover-at <t>（悬停到时间 t 那条标记的盾形中心）
mp.register_script_message('tl-hover', function(x, y)
    UI.tip_update(tonumber(x) or -1, tonumber(y) or -1)
end)
mp.register_script_message('tl-hover-at', function(t)
    local g = TL.geo
    local tt = tonumber(t)
    if not g or not tt then return end
    local tx = tt
    if g.snap then tx = (frame_of(tt, g.fps) or 0) / (g.fps or 25) end   -- P39 修：吸帧态标记画在帧头，悬停钩子也按帧头
    local x = g.x0 + (tx - g.t0) / math.max(1e-9, g.span) * g.rw
    local cx = math.floor(x) + 0.5
    local my = g.rl_y - (g.band or g.tick_h2) - g.mh * 0.5
    UI.tip_update(cx, my)
end)

-- P37 取证钩子：tl-hit-at <t> [dx] [dy] —— 在时间 t 的盾形中心（可加偏移）模拟一次点击
mp.register_script_message('tl-hit-at', function(t, dx, dy)
    local g = TL.geo
    local tt = tonumber(t)
    if not g or not tt then return end
    local tx = tt
    if g.snap then tx = (frame_of(tt, g.fps) or 0) / (g.fps or 25) end
    local x = g.x0 + (tx - g.t0) / math.max(1e-9, g.span) * g.rw
    local cx = math.floor(x) + 0.5 + (tonumber(dx) or 0)
    local my = g.rl_y - (g.band or g.tick_h2) - g.mh * 0.5 + (tonumber(dy) or 0)
    if TL.click then TL.click(cx, my) end
end)
-- P37 取证钩子：tl-hit-ov <frac> [dy] —— 在概览条上按比例取 x（0 = 左环心，1 = 右环心，<0 左暗段，>1 右暗段），
-- y = 概览行中线（可加 dy），模拟一次点击（走同一个 tl_click）。
mp.register_script_message('tl-hit-ov', function(frac, dy)
    local g = TL.geo
    if not g then return end
    local f = tonumber(frac) or 0.5
    local x = g.wx0 + (g.wx1 - g.wx0) * f
    local y = g.y_ov + (g.h_ov or 0) * 0.5 + (tonumber(dy) or 0)
    msg.verbose(string.format('tl-hit-ov frac=%s -> x=%.1f y=%.1f（wx0=%.1f wx1=%.1f）', tostring(frac), x, y, g.wx0, g.wx1))
    if TL.click then TL.click(x, y) end
end)
-- P37 取证钩子：tl-sel —— 打一行当前选中 / 播放头 / 模式 / 编辑态状态
mp.register_script_message('tl-sel', function()
    local sel = UI.tl_sel
    local ht = head_time()
    local gg = TL.geo
    log('时间轴·状态：sel=%s head=%.3f（帧 %s）mode=%s edit=%s range=%s',
        sel and string.format('t=%.3f', sel.t) or '无', tonumber(ht) or -1,
        tostring(frame_of(ht)), tostring(UI.mode), UI.edit and string.format('t=%.3f', UI.edit.t) or '无',
        gg and string.format('%.3f~%.3f wx=%.1f..%.1f', gg.t0, gg.t1, gg.wx0, gg.wx1) or '—')
end)


-- 第 9 条：内置 OSC 跟随样式 —— 老样式（按钮面板）要 mpv 自带的底部播放条；
-- Pr 风格（控制栏 + 时间轴）用我们自己的，就把内置 OSC 关掉。
-- 实测：`set osc no/yes` 能在运行时卸载/加载 @osc.lua（日志有 Unloading/Loading script @osc.lua），
-- 所以不用重启 mpv。老面板本来就带 osc_safe_margin（当年为躲 OSC 做的避让）⇒ 正好回到它的设计环境。
local function apply_osc_for_style()
    local want = (UI.style == 'prbar') and 'no' or 'yes'
    if mp.get_property('osc') ~= want then
        mp.set_property('osc', want)
        log('内置 OSC → %s（当前样式 %s）', want, UI.style)
    end
end

-- 两种样式各自"是否显示"；打开一个就关掉另一个（互斥只在这一处定义）
local function ui_style_shown(style)
    return (style == 'prbar') and UI.bar or UI.panel
end
local function ui_set_shown(style, on)
    if style == 'prbar' then
        UI.bar = on and true or false
        if UI.bar then UI.panel = false end
    else
        UI.panel = on and true or false
        if UI.panel then UI.bar = false end
    end
end

-- 第 9 条 r47：面板最小化 / 还原（设计 §六：缩成左下角一个小方块，点方块还原）
local function toggle_panel_min(state)
    if UI.style ~= 'panel' then
        notify('最小化只对按钮面板有效（当前是 Pr 风格控制栏）')
        return
    end
    if not UI.panel then ui_set_shown('panel', true) end     -- 面板没开时点 − 先把它打开
    UI.panel_drag = false                                    -- 第 9 条 r48：最小化/还原一律结束拖动
    UI.panel_drag_from = nil
    UI.panel_drag_off = nil
    UI.panel_drag_timer_disarm()
    UI.panel_min = (state == nil) and (not UI.panel_min) or (state == true)
    render_panel()
    if save_ui_state then save_ui_state() end
    log('面板最小化 → %s', tostring(UI.panel_min))
    if UI.panel_min then
        notify('面板已最小化：点左下角的小方块还原（或按 ' .. key_of('toggle-panel') .. '）')
    else
        notify('按钮面板已还原')
    end
end

local function toggle_panel(state)
    local style = (UI.style == 'prbar') and 'prbar' or 'panel'
    -- 第 9 条 r47：最小化状态下按 F2 = 还原（用户原文的要求）
    if state == nil and style == 'panel' and UI.panel and UI.panel_min then
        UI.panel_min = false
        render_panel()
        if save_ui_state then save_ui_state() end
        log('面板最小化 → false（F2 还原）')
        notify('按钮面板已还原')
        return
    end
    local on = (state == nil) and (not ui_style_shown(style)) or (state == true)
    ui_set_shown(style, on)
    if not on then UI.panel_min = false end    -- 关闭时"最小化"没有意义，下次打开按完整面板算
    if not on then UI.panel_drag = false; UI.panel_drag_from = nil; UI.panel_drag_off = nil; UI.panel_drag_timer_disarm() end   -- 第 9 条 r48：关面板也结束拖动
    render_panel()
    render_prbar()
    render_timeline()
    if save_ui_state then save_ui_state() end      -- 快捷键 / 按钮 / 脚本消息，任何路径都立即落盘
    if on then
        if style == 'prbar' then
            notify('Pr 风格控制栏已打开（' .. key_of('switch-osd') .. ' 换回按钮面板，'
                .. key_of('toggle-panel') .. ' 关闭）')
        else
            notify('按钮面板已打开：所有功能都能点（' .. key_of('toggle-panel') .. ' 关闭，'
                .. key_of('help') .. ' 帮助）')
        end
    else
        notify((style == 'prbar' and '控制栏' or '按钮面板') .. '已关闭')
    end
end

-- 第 8 条：F3 —— 在两种 OSD 样式之间切换（切完立即显示）
local function switch_osd_style()
    UI.style = (UI.style == 'prbar') and 'panel' or 'prbar'
    ui_set_shown(UI.style, true)
    apply_osc_for_style()          -- 换样式 = 连内置播放条一起换（老样式要 OSC，Pr 风格不要）
    render_panel()
    render_prbar()
    render_timeline()
    if UI.render_mode_badge then UI.render_mode_badge() end   -- P42：编辑态在 panel 样式下徽标要隐藏（切样式后清掉上次的）
    -- 状态机必须把"切到哪"打进日志（否则"没反应"和"切错了"分不清）
    log('OSD 样式切换 → %s（panel=%s bar=%s）', UI.style, tostring(UI.panel), tostring(UI.bar))
    if save_ui_state then save_ui_state() end
    if UI.style == 'prbar' then
        notify('OSD 样式：Pr 风格控制栏（' .. key_of('toggle-panel') .. ' 显示/隐藏，'
            .. key_of('switch-osd') .. ' 换回按钮面板）')
    else
        notify('OSD 样式：按钮面板（' .. key_of('toggle-panel') .. ' 显示/隐藏，'
            .. key_of('switch-osd') .. ' 换成 Pr 风格控制栏）')
    end
end

local function toggle_help(state)
    show_help(state)
    if save_ui_state then save_ui_state() end
    if UI.help then notify('帮助已显示（' .. key_of('help') .. ' 关闭；' .. key_of('toggle-panel') .. ' 打开按钮面板）') end
end

-- ============================== 标记模式（1.2.0「交织」③） ==============================
-- F10 开关；开启后接管四个裸键，向 Pr 源监视器看齐：
--   M            在当前播放头打标记   （Pr：添加标记）
--   Shift+M      跳到下一个标记
--   Ctrl+Shift+M 跳到上一个标记
--   Del          删除播放头处的标记
-- 为什么做成"模式"：mpv 里裸字母都被它自己占了（m=静音 等），而真机实测 ——
-- mp.add_key_binding 的绑定【能盖过 mpv 内置绑定】，但【用户自己的 input.conf 优先级更高】。
-- P39 后：默认（只读）已清掉写键（Ctrl+m / Alt+m / Alt+e / Ctrl+DEL）；可写 = F10 标记模式 或 编辑态。
-- 面板/控制栏的写按钮在只读下置灰（不注册点击）。
local MODE_KEYS = {
    { key = 'm',            name = 'add',            label = '打标记' },
    { key = 'Shift+m',      name = 'next',           label = '下一个标记' },
    { key = 'Ctrl+Shift+m', name = 'prev',           label = '上一个标记' },
    -- P39（2027-01-01）按 Pr 官方默认快捷键「标记菜单」审核后的终稿：
    --   I/O 标记入点/出点；Shift+I/O 转到入点/出点；Ctrl+Shift+I/O 清除入点/出点；
    --   Ctrl+Shift+X 清除入点和出点；Ctrl+Alt+M 清除所选标记。
    --   ENTER=从入点播放 是自创键（Pr 序列监视器的优化，源监视器没有）；Shift+DEL 别名已删。
    { key = 'ENTER',       name = 'play-in',         label = '从入点播放' },
    { key = 'i',           name = 'in-set',          label = '设入点' },
    { key = 'o',           name = 'out-set',         label = '设出点' },
    { key = 'Shift+i',     name = 'goto-in',         label = '转到入点' },
    { key = 'Shift+o',     name = 'goto-out',        label = '转到出点' },
    { key = 'Ctrl+Shift+i', name = 'clear-in',       label = '清除入点' },
    { key = 'Ctrl+Shift+o', name = 'clear-out',      label = '清除出点' },
    { key = 'Ctrl+Shift+x', name = 'inout-clear',    label = '清除入点和出点' },
    { key = 'Ctrl+Alt+m',   name = 'clear-selected', label = '清除所选标记' },
}

local EDIT_KEYS = {
    { key = 'LEFT',        name = 'edit-back1',      label = '-1 帧' },
    { key = 'RIGHT',       name = 'edit-fwd1',       label = '+1 帧' },
    { key = 'SHIFT+LEFT',  name = 'edit-back10',     label = '-10 帧' },
    { key = 'SHIFT+RIGHT', name = 'edit-fwd10',      label = '+10 帧' },
    -- 备选：与 mpv 自带的逐帧键习惯一致（字符键的送达比方向键更可靠）
    { key = ',',         name = 'edit-back1',      label = '-1 帧' },
    { key = '.',         name = 'edit-fwd1',       label = '+1 帧' },
    { key = '[',         name = 'edit-back10',     label = '-10 帧' },
    { key = ']',         name = 'edit-fwd10',      label = '+10 帧' },
    -- 颜色索引跟格式契约一致：0..7（0=绿 1=红 2=紫 3=橙 4=黄 5=白 6=蓝 7=青）
    { key = '0', name = 'edit-c0' }, { key = '1', name = 'edit-c1' },
    { key = '2', name = 'edit-c2' }, { key = '3', name = 'edit-c3' },
    { key = '4', name = 'edit-c4' }, { key = '5', name = 'edit-c5' },
    { key = '6', name = 'edit-c6' }, { key = '7', name = 'edit-c7' },
    { key = 't',     name = 'edit-text-t',     label = '改正文' },
    { key = 'DEL',   name = 'del-current',     label = '删除（模式=最近 / 编辑=这条）' },
    { key = 'ESC',   name = 'edit-exit',       label = '完成' },
}
local overlay_mode = new_overlay()
overlay_mode.z = 100                     -- P34：状态徽标压在控制栏 / 时间轴之上（z 越大越靠上；实测 z=50 盖住 z=0）

-- 注册时【一次性】把模式键与编辑键都绑上，运行时按状态路由。
-- 不在这里来回增删绑定：从某个键自己的回调里 remove 掉它自己，会让后续 add 的绑定整体失效
-- （真机现象：进编辑态后 16 个新绑定一个都不响应；对照：同一段代码在模式里工作正常）。
local EDIT_ACTION, MODE_ACTION = {}, {}
for _, spec in ipairs(EDIT_KEYS) do EDIT_ACTION[spec.name] = true end
for _, spec in ipairs(MODE_KEYS) do MODE_ACTION[spec.name] = true end
MODE_ACTION['del-current'] = true        -- 模式态=删最近的标记；编辑态=删这一条（其余动作由 MODE_KEYS 循环自动登记）

-- 模式态下的方向键：按【mpv 默认】前后跳（用户真机明确要求）。
-- 为什么需要显式做：模式开启时插件把编辑键也绑上了（LEFT → edit-back1，prio 38），
-- 已经盖过 mpv 默认的 seek，但模式态的路由只认 MODE_ACTION ⇒ 不显式处理就是"什么都没发生"。
-- 编辑态里这四个动作仍是"挪标记"，两者按状态分流。
local MODE_ARROW_SEEK = {
    ['edit-back1']  = { '-5', 'relative' },        -- 对应 mpv 默认 LEFT
    ['edit-fwd1']   = { '5',  'relative' },        -- 对应 mpv 默认 RIGHT
    ['edit-back10'] = { '-1', 'relative+exact' },  -- 对应 mpv 默认 SHIFT+LEFT
    ['edit-fwd10']  = { '1',  'relative+exact' },  -- 对应 mpv 默认 SHIFT+RIGHT
}

local function mode_dispatch(name)
    local fn = HANDLERS[name]
    if not fn then msg.warn('标记模式：找不到动作 ' .. tostring(name)); return end
    local editing = UI.edit ~= nil

    if editing then
        if name == 'play-in' then
            -- P42（2027-01-02）：编辑态下 Enter = 完成（保留改动退出），不触发「从入点播放」
            msg.verbose('编辑态按键 → ENTER = 完成编辑')
            if HANDLERS['edit-commit'] then HANDLERS['edit-commit']() end
            return
        end
        if EDIT_ACTION[name] then
            msg.verbose('编辑态按键 → ' .. tostring(name))
            fn()
        else
            msg.verbose('编辑态按键 → 忽略（模式键 ' .. tostring(name) .. '）')
        end
        return
    end
    local sk = MODE_ARROW_SEEK[name]
    if sk then
        msg.verbose('标记模式按键 → ' .. tostring(name) .. '（按 mpv 默认前后跳）')
        mp.commandv('seek', sk[1], sk[2])
        log('模式态方向键 → seek %s %s（与 mpv 默认一致）', sk[1], sk[2])
        return
    end
    if MODE_ACTION[name] then
        msg.verbose('标记模式按键 → ' .. tostring(name))
        fn()
    end
end
-- 开=逐个 add_key_binding，关=逐个 remove_key_binding。
-- 选这条而不是 section API，是因为**真机实测**过：add_key_binding 的绑定能盖过 mpv 内置键，
-- 而 section 那套在本机 mpv 上按 m 没有任何反应（同一个键、两种机制，行为不同）。
-- 另外 add_key_binding 的返回值在旧 mpv 上是 nil，所以不能用 返回值:disable() 那套。
local function mode_bindings_apply(on)
    local n = 0
    local all = {}
    for _, spec in ipairs(MODE_KEYS) do all[#all + 1] = spec end
    for _, spec in ipairs(EDIT_KEYS) do all[#all + 1] = spec end
    for _, spec in ipairs(all) do
        -- 绑定名必须【每个键唯一】：同一个动作可以有多个键（例如 edit-back1 = LEFT 和 ,），
        -- 若只用 spec.name 做绑定名，后注册的会【静默替换】前一个 —— 真机后果是
        -- 编辑态里方向键被 , . [ ] 顶掉、从来没生效过（本会话查 Shift 键问题时才发现）。
        local keytag = tostring(spec.key):gsub('[^%w]', '')
        local bname = 'source-markers-mode-' .. spec.name .. '-' .. keytag
        spec.default_key = spec.default_key or spec.key
        local ekey = eff_key(spec.name, spec.default_key)   -- 第 5 条：覆盖表可以改键或禁用
        if on and ekey then
            -- 每个键单独 pcall：某个键名若不被 mpv 接受，不至于拖垮整批；失败会写进日志（便于诊断）
            local ok, err = pcall(mp.add_key_binding, ekey, bname,
                                  function() mode_dispatch(spec.name) end)
            if ok then n = n + 1
            else log('绑定失败：key=%s name=%s err=%s', tostring(spec.key), bname, tostring(err)) end

        elseif type(mp.remove_key_binding) == 'function' then
            pcall(mp.remove_key_binding, bname)
            n = n + 1
        end
    end
    log('标记模式绑定：%s（处理 %d 个键；remove_key_binding=%s）',
        on and '已启用' or '已关闭', n, tostring(type(mp.remove_key_binding)))
end
local function edit_tc(t)
    if not t then return "--:--:--:--" end
    local fps = get_fps() or 25
    local whole = math.floor(t)
    local fr = math.floor((t - whole) * fps + 0.5)
    if fr >= math.max(1, math.floor(fps)) then fr = 0 whole = whole + 1 end
    return string.format('%s:%02d', os.date('!%H:%M:%S', whole), fr)
end
UI.edit_tc = edit_tc   -- P42：render_edit_panel 在它之前声明 → 经 UI 表晚绑定
-- ── P35（2026-12-27，用户调参定稿）：徽标「参数表」 ─────────────────────────────
-- 数值来自调参器 docs\提示框调参-标记模式与编辑态.html 的导出 JSON：
--   mode    = 1920×1080 那份（标记模式 1 行：贴右下角，tpl = '标记模式'）
--   mode_io = 1920×1080 那份（标记模式＋出入点行：贴右下角；padR=0 / wrap 64·17 / margin 18·11）
--   edit    = 1280×720 那份（单标记编辑态：贴左下角 x=sidePad=0，底边贴屏 marginB=0；
--             模板带行首空格缩进与 \n 换行，宽度 265/293/260 → bw 311 bh 66 @1280×720）
-- anchor: 'right' ⇒ x = max(sidePad, w−bw−marginR)；'left' ⇒ x = sidePad。
-- collide: 与时间轴/控制栏重叠时是否抬到控制区上方（定稿三态都 false＝不抬）。
-- 模板占位符 {time}/{color}/{body}/{mv1}/{mv10}/{col}/{txt}/{del}/{esc} 现场填；
-- 键名走 eff_key()（keys.conf 覆盖后跟着变），时间/颜色/正文取当前正在编辑的标记。
UI.badge_profiles = {
    mode = {
        sizeK = 0.84, sizeMin = 12, lhK = 1.13,
        padL = 6, padR = 6, padT = 6, padB = 6,
        wrapMargin = 60, wrapMin = 16, safeK = 1.03, safeAdd = 0,
        anchor = 'right', marginR = 31, marginB = 18, sidePad = 47, collide = false,
        tpl = { '标记模式' },
    },
    mode_io = {
        sizeK = 0.84, sizeMin = 12, lhK = 1.13,
        padL = 6, padR = 0, padT = 6, padB = 6,
        wrapMargin = 64, wrapMin = 17, safeK = 1.02, safeAdd = 0,
        anchor = 'right', marginR = 18, marginB = 11, sidePad = 47, collide = false,
        tpl = { '标记模式', '{io}' },
    },
    edit = {
        sizeK = 0.74, sizeMin = 12, lhK = 1.31,
        padL = 6, padR = 6, padT = 6, padB = 6,
        wrapMargin = 64, wrapMin = 17, safeK = 1.02, safeAdd = 0,
        anchor = 'left', marginR = 0, marginB = 0, sidePad = 0, collide = false,
        tpl = {
            '       编辑标记 {time} · 颜色 {color} · 正文「{body}」',
            '移动：{mv1} ±1帧 · {mv10} ±10帧 · 改颜色：{col} (0=绿 … 7=青)\n      {txt} 改正文 · {del} 删除 · ENTER 完成 · {esc} 取消(回滚)',
        },
    },
}

-- 徽标模板里用到的键名（可被 keys.conf 覆盖）：默认 , / . · [ / ] · 0-7 · T · DEL · ESC
UI.badge_key_tokens = function()
    local function kd(name, def, shown)
        local v = eff_key(name, def)
        if v == nil then return '—' end
        if v == def then return shown or def end
        return tostring(v)
    end
    local mv1 = kd('edit-back1', ',') .. ' / ' .. kd('edit-fwd1', '.')
    local mv10 = kd('edit-back10', '[') .. ' / ' .. kd('edit-fwd10', ']')
    local col, same = {}, true
    for ci = 0, 7 do
        local v = eff_key('edit-c' .. ci, tostring(ci))
        col[#col + 1] = kd('edit-c' .. ci, tostring(ci))
        if v ~= tostring(ci) then same = false end
    end
    return {
        mv1 = mv1, mv10 = mv10,
        col = same and '0-7' or table.concat(col, '/'),
        txt = kd('edit-text-t', 't', 'T'),   -- P39：Shift+Enter 已移除（改正文只剩 T）
        del = kd('del-current', 'DEL', 'DEL'),
        esc = kd('edit-exit', 'ESC', 'ESC'),
    }
end

UI.badge_fill = function(tpl, map)
    return (tostring(tpl):gsub('{([%w_]+)}', function(k) return map[k] or ('{' .. k .. '}') end))
end

local function render_mode_badge()
    local w, h = osd_size()
    -- 2027-01-01（用户）：文本输入期间让位 —— 编辑态按 T（或其它 ask_text 弹输入栏）时
    --   输入栏在底部，徽标会压在它上面 ⇒ UI_INPUT_HIDDEN 期间不画；答完/取消后由 redraw_ui 画回
    -- P39（2027-01-01）：三种徽标 —— 编辑态（左下，无锁） / 标记模式（右下，可点=切换启动默认，有锁标） /
    --   只读（右下，不可点，和「标记模式」同款样式：复用 badge_profiles.mode）
    local readonly = (not UI.mode and not UI.edit)
    -- P42：面板样式下编辑态由 4 行编辑面板接管（状态行 / 编辑颜色 / 挪帧+删除 / 改正文），旧的文字编辑徽标隐藏
    if UI.edit and UI.panel then
        set_overlay(overlay_mode, nil, w, h)
        mp.set_mouse_area(0, 0, 0, 0, 'sm_badge_hit')
        mp.commandv('disable-section', 'sm_badge_hit')
        UI.badge_geom = nil
        return
    end
    if not w or not h or UI_INPUT_HIDDEN then
        set_overlay(overlay_mode, nil, w, h)
        mp.set_mouse_area(0, 0, 0, 0, 'sm_badge_hit')
        mp.commandv('disable-section', 'sm_badge_hit')
        return
    end
    local prof
    if UI.edit then prof = UI.badge_profiles.edit
    elseif readonly then prof = UI.badge_profiles.mode
    elseif IN_FRAME or OUT_FRAME then prof = UI.badge_profiles.mode_io
    else prof = UI.badge_profiles.mode end
    local size = math.max(prof.sizeMin or 14, math.floor(ui_font() * prof.sizeK))
    local lh = math.floor(size * prof.lhK)
    local unit_budget = math.max(prof.wrapMin or 16, math.floor((w - prof.wrapMargin) / size))
    local accent = '&H4DE0FF&'
    local rows = {}
    local color_markup = nil   -- P38：编辑态里 {color} 那一个单字 → 真字 + 标记原色
    if readonly then
        rows[#rows + 1] = '只读'       -- P39：只读标（不可点）
    elseif UI.edit then
        local m = UI.edit
        local tk = UI.badge_key_tokens()
        tk.time = edit_tc(m.t)
        tk.color = UI.badge_color_slot     -- 先填占位（同宽同视觉单位）；折行后再换成 真字+着色
        tk.body = (m.comment and m.comment ~= '') and m.comment or '（空）'
        for _, t in ipairs(prof.tpl) do rows[#rows + 1] = UI.badge_fill(t, tk) end
        accent = '&H7CFF7C&'
        color_markup = { name = color_name(m.color or 0), ass = ass_color(m.color or 0) }
    else
        local tk = { io = inout_summary() .. (RANGE_ARMED and '　▶ 区间播放中' or '') }
        for _, t in ipairs(prof.tpl) do rows[#rows + 1] = UI.badge_fill(t, tk) end
    end
    local lines2 = {}
    for _, r in ipairs(rows) do
        for _, part in ipairs(wrap_visual(r, unit_budget)) do lines2[#lines2 + 1] = part end
    end
    local maxw = 0
    for _, r in ipairs(lines2) do
        local e = math.ceil(UI.badge_text_px(r, size) * prof.safeK + prof.safeAdd)
        if e > maxw then maxw = e end
    end
    -- P39：锁标（矢量画：锁梁 3 个矩形 + 锁体 1 个矩形，颜色同徽标文字 accent）
    --   只在 F10「标记模式」类徽标且 start_marker_mode 开时画；编辑态徽标 / 只读标不画。
    local lock_on = (not UI.edit) and (not readonly) and UI.start_marker_mode == true
    local lk_w = math.floor(size * 0.56)
    local lock_w = lock_on and (lk_w + math.floor(size * 0.30)) or 0
    local bw = math.min(w - 40, maxw + prof.padL + prof.padR + lock_w)
    local bh = lh * #lines2 + prof.padT + prof.padB
    local side = prof.sidePad or 0
    local x = (prof.anchor == 'left') and side or math.max(side, w - bw - prof.marginR)
    local y = math.max(side, h - bh - prof.marginB)
    if prof.collide and UI.bar and UI.style == 'prbar' and not UI_INPUT_HIDDEN then
        local bm = prbar_metrics()
        local top = bm.y
        local hit = (x < bm.x + bm.bar_w) and (x + bw > bm.x) and (y < bm.y + bm.bar_h) and (y + bh > bm.y)
        if o.tl then
            local tm = tl_metrics()
            if tm.y < top then top = tm.y end
            local thit = (x < tm.x + tm.width) and (x + bw > tm.x) and (y < tm.y + tm.height) and (y + bh > tm.y)
            if thit then hit = true end
        end
        if hit then y = math.max(side, top - bh - 10) end
    end
    msg.verbose(string.format('徽标：x=%d y=%d bw=%d bh=%d 行=%d 字号=%d%s', x, y, bw, bh, #lines2, size,
        UI.edit and ' [编辑态]' or (readonly and ' [只读]' or ((IN_FRAME or OUT_FRAME) and ' [模式+出入点]' or ' [模式]'))
            .. (lock_on and ' [锁标]' or '')))
    local lines = { rect_line(x, y, bw, bh, '&H000000&', '80') }
    if lock_on then
        local sw = math.max(1, math.floor(size * 0.085))
        local body_h = math.floor(size * 0.40)
        local sh = math.floor(size * 0.30)
        local lx = x + prof.padL
        local ly = y + prof.padT + math.floor(math.max(0, (lh - (sh + body_h)) / 2))
        lines[#lines + 1] = rect_line(lx + sw, ly, sw, sh + sw, accent, '00')            -- 锁梁左
        lines[#lines + 1] = rect_line(lx + lk_w - 2 * sw, ly, sw, sh + sw, accent, '00') -- 锁梁右
        lines[#lines + 1] = rect_line(lx + sw, ly, lk_w - 2 * sw, sw, accent, '00')      -- 锁梁顶
        lines[#lines + 1] = rect_line(lx, ly + sh, lk_w, body_h, accent, '00')            -- 锁体
    end
    for i, r in ipairs(lines2) do
        local lead = #(r:match('^ *') or '')
        local body = r:sub(lead + 1)
        if body ~= '' then
            -- libass 会把**行首空格吃掉**（实测 'abcdef' 与 '        abcdef' 起始 x 都是 101）
            -- ⇒ 缩进改成 x 偏移来画；宽度仍按含空格的整行算（badge_text_px 里空格 4.4 px@fs19），与调参器一致
            local lead_px = math.floor(lead * 4.4 * size / 19 + 0.5)
            local px, py = x + prof.padL + lock_w + lead_px, y + prof.padT + (i - 1) * lh
            local ci = color_markup and body:find(UI.badge_color_slot, 1, true) or nil
            if ci then
                -- P38：占位字换成「\1c 切到标记原色 → 颜色单字 → \1c 切回整块 accent」
                local pre, post = body:sub(1, ci - 1), body:sub(ci + #UI.badge_color_slot)
                local markup = ass_escape(pre) .. '{\\1c' .. color_markup.ass .. '}' .. ass_escape(color_markup.name)
                    .. '{\\1c' .. accent .. '}' .. ass_escape(post)
                lines[#lines + 1] = UI.text_line_markup(px, py, size, accent, markup, true)
            else
                lines[#lines + 1] = text_line(px, py, size, accent, body, true)
            end
        end
    end
    -- P39：F10「标记模式」徽标可点击 → 切换「启动默认」；只读标 / 编辑态徽标不可点（不注册命中区）
    local clickable = (not UI.edit) and (not readonly)
    if clickable then
        mp.commandv('define-section', 'sm_badge_hit', 'mbtn_left script-binding ' .. BIND_PREFIX .. 'badge-click', 'force')
        mp.commandv('enable-section', 'sm_badge_hit')
        mp.set_mouse_area(x, y, x + bw, y + bh, 'sm_badge_hit')
    else
        mp.set_mouse_area(0, 0, 0, 0, 'sm_badge_hit')
        mp.commandv('disable-section', 'sm_badge_hit')
    end
    UI.badge_geom = { x = x, y = y, w = bw, h = bh, clickable = clickable, readonly = readonly, lock = lock_on }
    set_overlay(overlay_mode, lines, w, h)
end

-- P39（2027-01-01）：点右下角「标记模式」徽标 → 切换启动默认 start_marker_mode（与当次 F10 开关互相独立）
--   开：下次启动直接进标记模式（徽标文字左边多一个矢量锁标）；关：下次启动只读。
UI.render_mode_badge = render_mode_badge   -- P42：switch_osd_style 在它之前声明 → 经 UI 表调用
UI.badge_click = function()
    if not (UI.mode and not UI.edit) then return end
    UI.start_marker_mode = not UI.start_marker_mode
    if save_ui_state then save_ui_state() end
    render_mode_badge()
    if UI.start_marker_mode then
        notify('下次启动将直接进入标记模式（再点徽标取消）')
    else
        notify('已取消：下次启动为只读（浏览 + 导入导出）')
    end
    log('启动默认标记模式 → %s', tostring(UI.start_marker_mode))
end
mp.add_key_binding(nil, 'badge-click', function() UI.badge_click() end)
mp.register_script_message('badge-click', function() UI.badge_click() end)

-- ── 编辑态（B）：在标记模式里按 Enter，编辑播放头处那条标记 ─────────────
-- 进态时把播放头吸到那条标记上（对应 Pr 里「双击标记跳过去」）；每次改动立即落盘。
-- 语义区分：编辑态里的 0-7 改【这一条】的颜色；Ctrl+0..7 改的是「下一条新标记用什么色」。

local function edit_bindings_apply(on)
    local n = 0
    for _, spec in ipairs(EDIT_KEYS) do
        local bname = 'source-markers-edit-' .. spec.name
        if on then
            mp.add_key_binding(spec.key, bname, function() mode_dispatch(spec.name) end)
            n = n + 1
        elseif type(mp.remove_key_binding) == 'function' then
            mp.remove_key_binding(bname)
            n = n + 1
        end
    end
    log('编辑态绑定：%s（处理 %d 个键）', on and '已启用' or '已关闭', n)
end

local function edit_follow()
    local m = UI.edit
    if m then mp.commandv('seek', string.format('%.3f', m.t), 'absolute+exact') end
end


-- P42（2027-01-02）：Enter = 完成（保留改动退出）；ESC = 取消（回滚到进入时，不入撤销栈）
local function edit_exit(quiet)
    if not UI.edit then return end
    UI.edit = nil                        -- 键位不动，回到模式路由
    UI.edit_snap = nil
    UI.edit_undo_depth = nil
    render_mode_badge()
    if not quiet then notify(UI.mode and '已退出编辑态（仍在标记模式）' or '已退出编辑态') end
    if redraw_ui then redraw_ui() end
end

UI.edit_cancel = function()
    local m = UI.edit
    if not m then return end
    local s = UI.edit_snap
    if s then
        m.t = s.t
        m.color = s.color
        m.comment = s.comment
    end
    -- ESC 回滚 = 不留痕迹：把编辑态期间进撤销栈的条目全部丢掉（不入撤销栈）
    if UNDO and UI.edit_undo_depth then
        while #UNDO.stack > UI.edit_undo_depth do table.remove(UNDO.stack) end
    end
    UI.edit, UI.edit_snap, UI.edit_undo_depth = nil, nil, nil
    sort_markers()
    save_sidecar()
    if redraw_ui then redraw_ui() else render_mode_badge() end
    notify('已取消编辑（回滚到进入时）')
    log('取消编辑（回滚）：t=%.3f color=%s comment=%s', m.t, tostring(m.color), tostring(m.comment))
end

-- P39（2027-01-01）：edit_enter() 已删（Shift+Enter 键位移除；进编辑只剩双击盾形 / 同帧 M 两条路 → edit_enter_marker）
-- 打开"指定那一条"的编辑态（edit_enter 找的是播放头附近那条；这里要精确到某一帧的那条）
local function edit_enter_marker(m)
    if UI.edit and UI.edit ~= m then
        notify('正在编辑另一条：先 Enter 完成 / ESC 取消')
        return
    end
    UI.edit = m
    UI.edit_snap = { t = m.t, color = m.color, comment = m.comment }
    UI.edit_undo_depth = UNDO and #UNDO.stack or 0
    edit_follow()
    render_mode_badge()
    if redraw_ui then redraw_ui() end      -- P42：编辑态面板立刻刷出来
    log('进入编辑态（同帧已有标记）：t=%.3f color=%s comment=%s', m.t, tostring(m.color), tostring(m.comment))
    notify(string.format('这一帧已有标记 → 直接编辑它 %s · Enter 完成 · ESC 取消 · 0-7 改色 · T 改正文 · ,/. 挪帧',
        edit_tc(m.t)))
end

local function edit_move(frames)
    local m = UI.edit
    if not m then return end
    local fps = get_fps() or 25
    local nt = m.t + frames / fps
    if nt < 0 then nt = 0 end
    local other = marker_at_same_frame(nt)
    if other and S.markers[other] ~= m then
        notify('那一帧已经有标记了（同一帧只能有一条）—— 没动')
        return
    end
    if UNDO then UNDO.push('挪帧') end
    m.t = nt
    m.tc = edit_tc(nt)
    sort_markers()
    save_sidecar()
    edit_follow()
    if redraw_ui then redraw_ui() else render_mode_badge() end   -- 移动后时间轴上的盾形位置要立刻跟着动（暂停时 time-pos 不触发）
    log('编辑态：移动 %+d 帧 → t=%.3f（%s）', frames, nt, m.tc)
    notify(string.format('标记 → %s', m.tc))
end

local function edit_set_color(i)
    local m = UI.edit
    if not m then return end
    if UNDO then UNDO.push('改颜色') end
    m.color = i
    save_sidecar()
    if redraw_ui then redraw_ui() else render_mode_badge() end
    notify(string.format('这条标记的颜色 → %s', color_name(i)))
end

local function edit_text()
    local m = UI.edit
    if not m then return end
    ask_text('这条标记的正文', m.comment or '', function(text)
        if text == nil then return end
        if UI.edit ~= m then return end
        if UNDO then UNDO.push('改正文') end
        m.comment = trim(text)
        save_sidecar()
        if redraw_ui then redraw_ui() else render_mode_badge() end
        notify('正文已改：' .. ((m.comment ~= '') and m.comment or '（空）'))
    end)
end

local function edit_delete()
    local m = UI.edit
    if not m then return end
    if UNDO then UNDO.push('删除这条') end
    for i, x in ipairs(S.markers) do
        if x == m then table.remove(S.markers, i) break end
    end
    UI.edit = nil
    save_sidecar()
    if redraw_ui then redraw_ui() else render_mode_badge() end
    notify('已删除这条标记')
end

local function color_handler(i) return function() edit_set_color(i) end end
HANDLERS['edit-exit']       = function() UI.edit_cancel() end     -- P42：ESC = 取消（回滚到进入时）
HANDLERS['edit-commit']     = function() edit_exit(false) end -- P42：Enter / 面板「完成」= 保留改动退出
HANDLERS['edit-delete']     = function() edit_delete() end    -- P42 编辑态面板「删除」
HANDLERS['edit-text']       = function() edit_text() end      -- P42 编辑态面板「改正文」
HANDLERS['edit-back1']      = function() edit_move(-1) end
HANDLERS['edit-fwd1']       = function() edit_move(1) end
HANDLERS['edit-back10']     = function() edit_move(-10) end
HANDLERS['edit-fwd10']      = function() edit_move(10) end
for i = 0, 7 do HANDLERS['edit-c' .. i] = color_handler(i) end
-- P42（2027-01-02 修）：编辑态面板按钮的 script-binding 名（无键绑定）—— 之前没注册，点了全无反应
for _, nm in ipairs({ 'edit-commit', 'edit-delete', 'edit-text', 'edit-back10', 'edit-back1', 'edit-fwd1', 'edit-fwd10' }) do
    mp.add_key_binding(nil, nm, function() local fn = HANDLERS[nm]; if fn then fn() end end)
end
for i = 0, 7 do
    mp.add_key_binding(nil, 'edit-c' .. i, function() local fn = HANDLERS['edit-c' .. i]; if fn then fn() end end)
end
-- 【步骤 1 占位】Enter = 从入点播放：真正的区间播放与出入点在步骤 2/3 接入；
-- 先只提示，用来验证键位本身（Enter 已从「改正文」腾出来交给播放）。
HANDLERS['in-set']      = function() if not UI.can_write() then UI.readonly_notify() return end set_in_point() end
HANDLERS['out-set']     = function() if not UI.can_write() then UI.readonly_notify() return end set_out_point() end
HANDLERS['inout-clear'] = clear_inout
HANDLERS['play-in'] = play_from_in
HANDLERS['edit-text-t']     = edit_text

-- DEL 只绑一次（绑两次会被后注册的覆盖，ENTER 就是这么坏掉的）：
-- 不在编辑态时等价于原来的"删最近的标记"，在编辑态时删当前这条。
HANDLERS['del-current'] = function()
    if not UI.can_write() then UI.readonly_notify() return end
    if UI.edit then edit_delete() else delete_nearest() end
end
-- P39（2027-01-01）：Ctrl+Shift+I / Ctrl+Shift+O 清除单端；Ctrl+Alt+M 清除所选标记（Pr 键表）
HANDLERS['clear-in'] = function()
    if not IN_FRAME then notify('还没有入点（按 I 设入点）'); return end
    if UNDO then UNDO.push('清除入点') end
    IN_FRAME = nil
    notify('已清除入点')
    log('已清除入点')
    if redraw_ui then redraw_ui() end
end
HANDLERS['clear-out'] = function()
    if not OUT_FRAME then notify('还没有出点（按 O 设出点）'); return end
    if UNDO then UNDO.push('清除出点') end
    OUT_FRAME = nil
    notify('已清除出点')
    log('已清除出点')
    if redraw_ui then redraw_ui() end
end
HANDLERS['clear-selected'] = function()
    local mk = UI.tl_sel
    if not mk then notify('没有选中的标记（先在时间轴上点一个盾形）'); return end
    if UNDO then UNDO.push('清除所选标记') end
    for i, x in ipairs(S.markers) do
        if x == mk then table.remove(S.markers, i) break end
    end
    if UI.edit == mk then UI.edit, UI.edit_snap, UI.edit_undo_depth = nil, nil, nil end
    UI.tl_sel = nil
    save_sidecar()
    update_overlay()
    if redraw_ui then redraw_ui() end
    notify('已清除所选标记 t=' .. string.format('%.3f', mk.t))
    log('清除所选标记：t=%.3f', mk.t)
end

-- ── 第 8 条 步骤 3：控制栏按钮的鼠标点击 ──────────────────────────────
-- 与旧面板同一套机制（每个按钮一个 section、里面 mbtn_left 指向一个 script-binding）。
-- 这里每个按钮注册一个**无键绑定**：mp.add_key_binding 的 key 传 nil ⇒ 只能被
-- script-binding 触发，**不占任何键**，也不出现在帮助 / 面板 / 键位表里。
local function bar_run(name)
    local fn = HANDLERS[name]
    if not fn then msg.warn('控制栏：找不到动作 ' .. tostring(name)); return end
    log('控制栏点击 → %s', tostring(name))
    fn()
end

-- 「转到入/出点」「前后一帧」「播放/暂停」在标记模式里才有键位，而控制栏是常显的 ⇒ 补等价动作
HANDLERS['goto-in'] = function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    if not IN_FRAME then notify('还没有入点（按 I 设入点）'); return end
    seek_to(frame_seconds(IN_FRAME))
    log('转到入点：帧 %d t=%.3f', IN_FRAME, frame_seconds(IN_FRAME))
end
HANDLERS['goto-out'] = function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    if not OUT_FRAME then notify('还没有出点（按 O 设出点）'); return end
    seek_to(frame_seconds(OUT_FRAME))
    log('转到出点：帧 %d t=%.3f', OUT_FRAME, frame_seconds(OUT_FRAME))
end
HANDLERS['back1'] = function() mp.commandv('frame-back-step') end
HANDLERS['fwd1']  = function() mp.commandv('frame-step') end
HANDLERS['play']  = function() mp.commandv('cycle', 'pause') end

-- 第 8 条 步骤 4：截取当前帧（Pr 的相机按钮）—— 存到素材同目录的 `截图\` 下，**不带 OSD**
local function shot_timecode(t)
    local ms = math.floor((t - math.floor(t)) * 1000 + 0.5)
    local sec = math.floor(t)
    return string.format('%02d.%02d.%02d.%03d', math.floor(sec / 3600),
        math.floor(sec % 3600 / 60), sec % 60, ms)
end

local function shot_frame()
    local t = head_time()
    if not t then notify('还没有打开文件'); return end
    local path = mp.get_property('path')
    if not is_local_file(path) then notify('截取当前帧：只支持本地文件'); return end
    local dir = dir_of(path)
    if not dir then notify('截取当前帧：拿不到素材目录'); return end
    local outdir = dir .. '\\截图'
    ensure_dir(outdir)
    local stem = string.format('%s-%s', base_of(path), shot_timecode(t))
    local target = outdir .. '\\' .. stem .. '.png'
    local n = 1
    while file_exists(target) and n < 999 do
        n = n + 1
        target = string.format('%s\\%s-%d.png', outdir, stem, n)
    end
    -- 'video' = 只要画面：**不带字幕 / 不带 OSD**
    -- （不给 flags 时 mpv 默认按 subtitles 处理，会把 OSD 一起烤进图里）
    mp.commandv('screenshot-to-file', target, 'video')
    log('截取当前帧：t=%.3f → %s', t, target)
    -- 截图是异步的：等文件真落盘再报路径（否则又成了"发出去就算成功"）
    mp.add_timeout(0.7, function()
        if file_exists(target) then
            notify('已截取当前帧：' .. target)
            log('截取当前帧完成：%s', target)
        else
            notify('截取当前帧失败（没找到产物）：' .. target)
            msg.warn('截取当前帧失败：' .. target)
        end
    end)
end
HANDLERS['shot'] = shot_frame
-- 控制栏最左那对"跳标记"：复用既有的 step_marker（与 Alt+n/Alt+p、Shift+M/Ctrl+Shift+M 同一套逻辑）
HANDLERS['prev-marker'] = function() step_marker(-1) end
HANDLERS['next-marker'] = function() step_marker(1) end

for _, spec in ipairs(PRBAR_BTN) do
    local ok, err = pcall(mp.add_key_binding, nil, 'bar-' .. spec.name,
        function() bar_run(spec.name) end)
    if not ok then
        msg.warn(string.format('控制栏按钮绑定失败（bar-%s）：%s', spec.name, tostring(err)))
    end
end

local function set_marker_mode(on, quiet)
    UI.mode = (on == nil) and (not UI.mode) or (on == true)
    if not UI.mode and UI.edit then edit_exit(true) end      -- 关模式就别留着编辑态
    mode_bindings_apply(UI.mode)
    -- P39：徽标（只读标/标记模式标）与面板置灰都要跟着状态刷新
    if redraw_ui then redraw_ui() else render_mode_badge() end
    if not quiet then
        if UI.mode then
            notify('标记模式：M 打标记 · Shift+M 下一个 · Ctrl+Shift+M 上一个 · Del 删除 · Enter 从入点播放 · I/O 设入出点 · Shift+I/O 转到入出点 · Ctrl+Shift+I/O 清除单端 · Ctrl+Alt+M 清除所选 · F10 退出')
        else
            notify('已退出标记模式（只读）')
        end
    end
    -- P39：不再记忆 UI.mode（不写 ui.json 的 mode）；启动默认见 start_marker_mode
end

-- 与 Pr 一致：在**已有标记**的位置按「打标记」→ 不打新的，而是**打开这一条的编辑**
-- （Pr 里按 M 落在已有标记上就是弹它的编辑框）。键位 M（F10 内）/ 面板按钮 / 控制栏第一个按钮
-- 全都走 HANDLERS['add']，所以只改注册处那一行即可覆盖四条路径。
local function add_or_edit()
    if not UI.mode then UI.readonly_notify() return end   -- P39：只读下不能打标记、不能进编辑（不再静默开 F10）
    local t = head_time()
    local idx = t and marker_at_same_frame(t) or nil
    if not idx then
        add_marker(nil)
        return
    end
    local m = S.markers[idx]
    if UI.edit == m then
        notify('已经在编辑这一条：Enter 完成 / ESC 取消')
        return
    end
    edit_enter_marker(m)
end

-- P37（2027-01-01）时间轴标记的选中态 / 双击进编辑。
-- tl_click 定义在前面（那时 edit_enter_marker / set_marker_mode 还没定义）⇒ 通过 UI.* 间接调用。
UI.tl_marker_select = function(mk)
    UI.tl_sel = mk
    log('时间轴·点击标记盾形 → 选中 t=%.3f（帧 %s）', mk.t, tostring(frame_of(mk.t)))
end
UI.tl_marker_clear = function()
    if UI.tl_sel then
        log('时间轴·点刻度带空白 → 取消选中 t=%.3f', UI.tl_sel.t)
        UI.tl_sel = nil
    end
end
UI.tl_marker_dbl = function(mk)
    UI.tl_sel = mk
    if UI.edit == mk then
        notify('已经在编辑这一条：Enter 完成 / ESC 取消')
        return
    end
    if not UI.mode then
        -- P39：只读下双击只给提示、不进编辑；第一击的「选中 + 帧精确跳转」照常
        UI.readonly_notify()
        log('时间轴·双击标记盾形（只读）→ 提示，不进编辑 t=%.3f', mk.t)
        return
    end
    edit_enter_marker(mk)
    log('时间轴·双击标记盾形 → 进编辑态 t=%.3f', mk.t)
    render_timeline()
end



----------------------------------------------------------------------
-- P44（2027-01-02）：按序跳转 —— 自绘 OSD 列表（替代 mp.input.select）
--   外观与老列表一致（`序号  时间码  正文`），唯一区别：序号列的颜色 = 该标记的颜色。
--   键：↑↓ 移动 / PgUp PgDn 翻页 / Enter 跳转 / ESC 关闭；滚轮滚动；鼠标点行。
----------------------------------------------------------------------
UI.goto_overlay = new_overlay()
UI.goto_overlay.z = 120
UI.goto_list = nil

UI.goto_keys = {
    { key = 'UP',     name = 'goto-list-up' },
    { key = 'DOWN',   name = 'goto-list-down' },
    { key = 'PGUP',   name = 'goto-list-pgup' },
    { key = 'PGDWN',  name = 'goto-list-pgdwn' },
    { key = 'ENTER',  name = 'goto-list-ok' },
    { key = 'ESC',    name = 'goto-list-cancel' },
    { key = 'WHEEL_UP',   name = 'goto-list-wheelup' },
    { key = 'WHEEL_DOWN', name = 'goto-list-wheeldown' },
}

-- P44（2027-01-02 改）：直接打字就过滤（像 mpv 自带 input.select 那样）——
--   列表打开期间，给可打印 ASCII 字符各绑一个无键名的 key binding（mpv 键位优先于内置默认键），
--   按到就把字符追加进 filter；BACKSPACE 删末字符。关闭时全部 remove。
UI.goto_char_keys = {}
UI.goto_append = function(ch)
    local gl = UI.goto_list
    if not gl then return end
    gl.filter = tostring(gl.filter or '') .. ch
    gl.sel, gl.top = 1, 1
    UI.goto_render()
end
UI.goto_backspace = function()
    local gl = UI.goto_list
    if not gl then return end
    gl.filter = tostring(gl.filter or ''):gsub('[%z\1-\127\194-\244][\128-\191]*$', '')
    gl.sel, gl.top = 1, 1
    UI.goto_render()
end
UI.goto_bind_chars = function()
    UI.goto_unbind_chars()
    local chars = {}
    for c = 33, 126 do chars[#chars + 1] = string.char(c) end
    chars[#chars + 1] = ' '
    for _, ch in ipairs(chars) do
        local key = (ch == ' ') and 'SPACE' or ch
        local nm = 'goto-ch-' .. string.format('%02x', string.byte(ch))
        if pcall(mp.add_key_binding, key, nm, function() UI.goto_append(ch) end) then
            UI.goto_char_keys[#UI.goto_char_keys + 1] = nm
        end
    end
    if pcall(mp.add_key_binding, 'BS', 'goto-ch-bs', function() UI.goto_backspace() end) then   -- mpv 键名是 BS（BACKSPACE 不是合法键名）
        UI.goto_char_keys[#UI.goto_char_keys + 1] = 'goto-ch-bs'
    end
end
UI.goto_unbind_chars = function()
    for _, nm in ipairs(UI.goto_char_keys or {}) do pcall(mp.remove_key_binding, nm) end
    UI.goto_char_keys = {}
end

UI.goto_page = function()
    local _, h = osd_size()
    local size = math.max(14, math.floor(ui_font() * 0.85))
    return math.max(4, math.min(12, math.floor((h * 0.6) / (size * 1.5))))
end

-- P44（2027-01-02 反馈修）：检索 —— 老 input.select 可以打字过滤；自绘列表按 / 弹一个输入框，
--   输入序号 / 正文片段 / 时间码片段过滤（空 = 不过滤）
UI.goto_match = function(i, ftxt)
    if ftxt == nil or ftxt == '' then return true end
    local m = S.markers[i]
    if tostring(i) == ftxt then return true end
    local c = tostring(m.comment or ''):lower()
    if c:find(ftxt, 1, true) then return true end
    local tc = to_timecode(m.t, get_fps() or 25):lower()
    if tc:find(ftxt, 1, true) then return true end
    return false
end

UI.goto_render = function()
    if not UI.goto_list then return end
    local w, h = osd_size()
    if not w or not h then return end
    local n = #S.markers
    local size = math.max(14, math.floor(ui_font() * 0.85))
    local lh = math.floor(size * 1.45)
    local pad = math.max(8, math.floor(size * 0.5))
    local rpp = UI.goto_page()
    local ftxt = tostring(UI.goto_list.filter or ''):lower()
    local view = {}
    for i = 1, n do
        if UI.goto_match(i, ftxt) then view[#view + 1] = i end
    end
    local vn = #view
    local sel, top = UI.goto_list.sel, UI.goto_list.top
    if sel < 1 then sel = 1 end
    if sel > vn then sel = vn end
    if sel < 1 then sel = 1 end
    if sel < top then top = sel end
    if sel > top + rpp - 1 then top = sel - rpp + 1 end
    if top < 1 then top = 1 end
    if top > math.max(1, vn - rpp + 1) then top = math.max(1, vn - rpp + 1) end
    UI.goto_list.sel, UI.goto_list.top = sel, top
    local fps = get_fps() or 25
    -- P44（反馈）：宽度按「全部标记里最长的一行」定，不足默认宽时用默认宽 → 翻页不再横跳
    local idxw = 0
    local maxw = 0
    for i = 1, n do
        local m = S.markers[i]
        local iw = math.ceil(UI.badge_text_px(tostring(i), size))
        if iw > idxw then idxw = iw end
        local wpx = iw + 8 + UI.label_px(to_timecode(m.t, fps) .. '   ' .. tostring(m.comment or ''), size)
        if wpx > maxw then maxw = wpx end
    end
    local rows = {}
    for j = top, math.min(vn, top + rpp - 1) do
        local i = view[j]
        local m = S.markers[i]
        local idx_s = tostring(i)
        local rest = to_timecode(m.t, fps) .. '   ' .. tostring(m.comment or '')
        local iw = math.ceil(UI.badge_text_px(idx_s, size))
        rows[#rows + 1] = { i = i, idx = idx_s, rest = rest, iw = iw }
    end
    local head = '跳到哪个标记？  ' .. top .. '-' .. math.min(vn, top + rpp - 1) .. ' / ' .. vn
    if ftxt ~= '' then head = head .. '   搜索：' .. tostring(UI.goto_list.filter) .. '  （退格删字 · ESC 关闭）' end
    local hw = UI.label_px(head, size)
    if hw > maxw then maxw = hw end
    local bw_default = math.floor(size * 22)                -- 默认固定宽（约 22 个字宽）
    local bw = math.min(w - 40, math.max(bw_default, maxw + pad * 2 + 8))
    local bh = pad * 2 + lh * (#rows + 1)
    local x0 = math.floor((w - bw) / 2)
    local y0 = math.floor((h - bh) / 2)
    local lines = { round_rect_line(x0, y0, bw, bh, 6, '&H141414&', '10') }
    lines[#lines + 1] = text_line(x0 + pad, y0 + pad, size, '&H7FB8FF&', head, true)
    local hits = {}
    local yy = y0 + pad + lh
    for _, r in ipairs(rows) do
        if r.i == sel then
            lines[#lines + 1] = rect_line(x0 + 4, yy - 1, bw - 8, lh, '&H4A4A4A&', '30')
        end
        local m = S.markers[r.i]
        local ix = x0 + pad
        lines[#lines + 1] = text_line(ix, yy, size, ass_color(m.color or 0), r.idx, true)
        local rx = ix + idxw + 8
        lines[#lines + 1] = text_line(rx, yy, size, '&HFFFFFF&', r.rest, false)
        hits[#hits + 1] = { y0 = yy, y1 = yy + lh, i = r.i }
        yy = yy + lh
    end
    if #rows == 0 then
        lines[#lines + 1] = text_line(x0 + pad, yy, size, '&H9A9A9A&', '（无匹配；退格删字，ESC 关闭）', false)
    end
    UI.goto_list.view = view
    UI.goto_list.hits = hits
    set_overlay(UI.goto_overlay, lines, w, h)
    mp.commandv('define-section', 'sm_goto_list', 'mbtn_left script-binding ' .. BIND_PREFIX .. 'goto-list-click', 'force')
    mp.commandv('enable-section', 'sm_goto_list')
    mp.set_mouse_area(x0, y0, x0 + bw, y0 + bh, 'sm_goto_list')
end

UI.goto_close = function()
    if not UI.goto_list then return end
    UI.goto_list = nil
    if type(mp.remove_key_binding) == 'function' then
        for _, k in ipairs(UI.goto_keys) do pcall(mp.remove_key_binding, k.name) end
        UI.goto_unbind_chars()
    end
    mp.commandv('disable-section', 'sm_goto_list')
    mp.set_mouse_area(0, 0, 0, 0, 'sm_goto_list')
    local w, h = osd_size()
    set_overlay(UI.goto_overlay, nil, w, h)
    msg.verbose('按序跳转：列表关闭')
end

UI.goto_move = function(d)
    if not UI.goto_list then return end
    local vn = #(UI.goto_list.view or {})
    local s = UI.goto_list.sel + d
    if s < 1 then s = 1 end
    if s > vn then s = vn end
    if s < 1 then s = 1 end
    UI.goto_list.sel = s
    UI.goto_render()
end

UI.goto_ok = function()
    if not UI.goto_list then return end
    local view = UI.goto_list.view or {}
    local idx = view[UI.goto_list.sel]
    UI.goto_close()
    if idx then goto_marker(idx) end
end

UI.goto_key_handler = function(name)
    return function()
        if not UI.goto_list then return end
        if name == 'goto-list-up' then UI.goto_move(-1)
        elseif name == 'goto-list-down' then UI.goto_move(1)
        elseif name == 'goto-list-pgup' then UI.goto_move(-UI.goto_page())
        elseif name == 'goto-list-pgdwn' then UI.goto_move(UI.goto_page())
        elseif name == 'goto-list-ok' then UI.goto_ok()
        elseif name == 'goto-list-cancel' then UI.goto_close()
        elseif name == 'goto-list-wheelup' then UI.goto_move(-1)
        elseif name == 'goto-list-wheeldown' then UI.goto_move(1)
        end
    end
end

UI.open_goto_list = function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    if #S.markers == 0 then notify('还没有标记'); return end
    UI.goto_list = { sel = 1, top = 1, filter = '' }
    for _, k in ipairs(UI.goto_keys) do
        pcall(mp.add_key_binding, k.key, k.name, UI.goto_key_handler(k.name))
    end
    UI.goto_bind_chars()
    UI.goto_render()
    msg.verbose(string.format('按序跳转：自绘列表已打开（%d 条）', #S.markers))
end

mp.add_key_binding(nil, 'goto-list-click', function()
    if not UI.goto_list or not UI.goto_list.hits then return end
    local p = mp.get_property_native('mouse-pos')
    if not p or not p.y then return end
    for _, hh in ipairs(UI.goto_list.hits) do
        if p.y >= hh.y0 and p.y <= hh.y1 then
            local idx = hh.i
            UI.goto_close()
            goto_marker(idx)
            return
        end
    end
end)

mp.register_script_message('goto-list-pick', function(idx)
    if not UI.goto_list then return end
    local i = tonumber(idx) or UI.goto_list.sel
    UI.goto_close()
    goto_marker(i)
end)

-- 面板 / 帮助 / 标记模式徽标的重绘入口：给「改了状态但没经过鼠标事件」的路径用（例如切换颜色）
redraw_ui = function()
    render_panel()      -- P42：不显示时自清 overlay；编辑态时即使 UI.panel 关也要画编辑面板
    if UI.bar then render_prbar() end
    render_timeline()
    if UI.help then show_help(true) end
    render_mode_badge()
end

-- 悬停高亮：鼠标位置变化时只重绘必要的部分
local hover_pending = false
local MOUSE_LOG_AT, MOUSE_LAST = 0, { -1, -1 }
local function on_mouse_pos(_, pos)
    if type(pos) ~= 'table' then return end
    local mx, my = tonumber(pos.x) or 0, tonumber(pos.y) or 0
    if UI.tip_update then UI.tip_update(mx, my) end     -- P37：悬停标记 tooltip（不需要面板/控制栏在场）
    if not UI.panel and not UI.bar then return end
    -- 第 9 条 r48-3：拖动中按鼠标跟随。保持抓起时的 (dx,dy) 偏移，面板左上角 = 鼠标 - 偏移；
    -- 位置交给 render_panel 里的 panel_clamp 夹紧 ⇒ 触边后 ⠿ 停住、鼠标继续外走也不再动。
    -- 16 ms 节流：mouse-pos 事件比 60 Hz 密时不必每次都重画 + 重注册 40 个 input section。
    if UI.panel_drag and UI.panel and UI.panel_drag_off then
        local tnow = os.clock()
        UI.drag_last_at = mp.get_time()      -- 出窗判定只看它：事件停了 = 鼠标出窗（见 panel_drag_edge_check）
        UI.drag_moved = true
        if not UI.drag_at or tnow - UI.drag_at >= 0.016 then
            UI.drag_at = tnow
            UI.panel_pos = { mx - UI.panel_drag_off.dx, my - UI.panel_drag_off.dy }
            render_panel()
            if tnow - (UI.drag_log_at or 0) > 0.25 then
                UI.drag_log_at = tnow
                local gg = UI.panel_geom
                log('面板跟随 鼠标 %d,%d → 面板 %s,%s（偏移 %d,%d）', mx, my,
                    gg and gg.x or '?', gg and gg.y or '?',
                    math.floor(UI.panel_drag_off.dx + 0.5), math.floor(UI.panel_drag_off.dy + 0.5))
            end
        end
    end
    local hit = nil
    local lists = UI.bar and PRBAR_BUTTONS or PANEL_BUTTONS
    for _, b in ipairs(lists) do
        if mx >= b.x and mx <= b.x + b.w and my >= b.y and my <= b.y + b.h then hit = b.name break end
    end
    -- 诊断：鼠标位置只要动了就记一行（0.25s 节流）—— 鼠标类问题只能靠这条中间量
    local now = os.clock()
    if now - MOUSE_LOG_AT > 0.25
        and (math.abs(mx - MOUSE_LAST[1]) > 2 or math.abs(my - MOUSE_LAST[2]) > 2) then
        MOUSE_LOG_AT = now
        MOUSE_LAST = { mx, my }
        msg.verbose(string.format('鼠标 %d,%d → 悬停 %s', mx, my, hit and tostring(hit) or '（空白）'))
    end
    if hit ~= UI.hover then
        UI.hover = hit
        if not hover_pending then
            hover_pending = true
            mp.add_timeout(0.05, function()
                hover_pending = false
                if UI.bar then render_prbar() else render_panel() end
            end)
        end
    end
end

----------------------------------------------------------------------
-- 动作表 → 快捷键 + 帮助 + 面板（三者同源）
----------------------------------------------------------------------

local function register(action, handler)
    ACTIONS[#ACTIONS + 1] = action
    HANDLERS[action.name] = handler
end

register({ name = 'add', label = '打标记', mode_only = true,   -- P39：默认键位清掉（写）；键在 F10 的 M
    help = '在播放头打一个标记（用当前颜色）；同一帧不会重复打 —— 这一帧已有标记时，直接打开它的编辑（与 Pr 一致）' },
    function() add_or_edit() end)

register({ name = 'add-prompt', label = '打标记 + 正文', mode_only = true,
    help = '打标记并输入正文 —— 正文会成为 Pr 里的标记名' }, function()
    if not UI.can_write() then UI.readonly_notify() return end   -- P39：只读拦截
    ask_text('标记正文（会成为 Pr 里的标记名）', '', function(text)
        if text == nil then return end
        add_marker(text)
    end)
end)

for i = 0, 7 do
    -- P39：Ctrl+1..8 → Ctrl+0..7（与编辑态 0–7 对齐）；只读下保留键位、拦截 + 提示
    register({ key = 'Ctrl+' .. tostring(i), name = 'color-' .. tostring(i),
        label = color_name(i), color = i, compact = true,
        help = string.format('把当前颜色设为 %d（%s）；只读下会被拦截（仅 F10 标记模式可用）', i, color_name(i)) },
        function()
            if not UI.can_write() then UI.readonly_notify() return end
            set_color(i)
        end)
end

register({ key = 'Ctrl+l', name = 'toggle-list', label = '标记列表',
    help = '显示 / 隐藏标记列表' }, toggle_list)
register({ key = 'Alt+n', name = 'next', label = '下一个标记',
    help = '跳到下一个标记（帧精确）' }, function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    step_marker(1)
end)
register({ key = 'Alt+p', name = 'prev', label = '上一个标记',
    help = '跳到上一个标记' }, function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    step_marker(-1)
end)
register({ key = 'Alt+g', name = 'goto-prompt', label = '按序跳转',
    help = '按序号跳到某个标记（自绘列表：↑↓ 选 / PgUp PgDn 翻页 / Enter 跳转 / ESC 关闭）' }, function()
    UI.open_goto_list()   -- P44：自绘 OSD 列表（序号列颜色 = 该标记颜色）
end)
register({ name = 'edit-nearest', label = '改正文', mode_only = true,   -- P39：默认键位清掉（写）
    help = '编辑离播放头最近的标记的正文（默认 ±1 秒内）' }, function()
    if not UI.can_write() then UI.readonly_notify() return end
    local idx = nearest_index()
    if not idx then notify(string.format('附近 %g 秒内没有标记（当前共 %d 条）', NEAREST_WINDOW, #S.markers)) return end
    ask_text('编辑正文（会成为 Pr 里的标记名）', S.markers[idx].comment or '', function(text)
        if text == nil then return end
        edit_nearest(text)
    end)
end)
register({ name = 'delete-nearest', label = '删除标记', mode_only = true,   -- P39：默认键位清掉（写）
    help = '删除离播放头最近的标记（默认 ±1 秒内）' }, function()
    if not UI.can_write() then UI.readonly_notify() return end
    delete_nearest()
end)
-- 导出两种：默认覆盖同名文件（好找、不堆积）；Ctrl+Shift+E 带时间戳另存（保留每一次的版本）
local function export_prompt(stamped)
    ask_text('导出到（回车用默认路径）', default_export_path(stamped), function(text)
        if text == nil then return end
        if trim(text) == '' then text = default_export_path(stamped) end
        export_to(text)
    end)
end
-- 导出免回车：默认路径已经高度可预期，所以 Ctrl+E / Ctrl+Shift+E 直接落盘，不再弹框。
-- 需要自己选路径时才用 Ctrl+Alt+E（保留原来的输入框）。
register({ key = 'Ctrl+e', name = 'export-prompt', label = '导出标记',
    help = '直接导出（覆盖同名文件，不再弹框）' }, function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    export_to(default_export_path(false))
end)
register({ key = 'Ctrl+Shift+e', name = 'export-stamped', label = '导出标记（另存为迭代）',
    help = '直接导出并带时间戳（不覆盖，保留每一次的版本）' }, function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    export_to(default_export_path(true))
end)
register({ key = 'Ctrl+Alt+e', name = 'export-as', label = '导出标记（指定路径）',
    help = '弹出输入框，自己指定导出到哪个文件' }, function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    export_prompt(false)
end)
register({ key = 'Ctrl+i', name = 'import-prompt', label = '导入标记',
    help = '导入标记：先列同目录同名 CSV（含另存迭代的时间戳文件）选一个；末行「浏览……」手输路径' }, function()
    if UI.edit then notify('正在编辑：先 Enter 完成 / ESC 取消'); return end
    import_pick()
end)
register({ key = 'F1', name = 'help', label = '帮助',
    help = '显示 / 隐藏这份帮助' }, function() toggle_help() end)
register({ key = 'F2', name = 'toggle-panel', label = 'OSD 显示/隐藏',
    help = '显示 / 隐藏当前 OSD（按钮面板 或 Pr 风格控制栏；用 F3 换样式）' }, function() toggle_panel() end)

-- 第 9 条 r47：面板最小化（标题行右侧的 −）。缩成左下角一个小方块，点它还原。
register({ key = 'Alt+F2', name = 'panel-min', label = '−',
    help = '把按钮面板缩成左下角一个小方块（点方块还原；最小化状态下按 F2 也还原）' },
    function() toggle_panel_min() end)

-- 第 9 条 r48：面板抓手（标题行最左的 ⠿）。键位和点抓手等价 —— 面板最小化/隐藏时
-- 也能用键盘切换；拖动中按 ESC 取消并回原位。
register({ key = 'Alt+F3', name = 'panel-grab', label = '⠿',
    help = '拖动面板：点一下抓起，再点一下放下（键盘同效）；拖动中按 ESC 取消并回原位' },
    function() UI.panel_grab_toggle() end)

register({ key = 'F3', name = 'switch-osd', label = '切换 OSD 样式',
    help = '在「按钮面板」和「Pr 风格控制栏」之间切换（切完立即显示）' }, function() switch_osd_style() end)

register({ key = 'F10', name = 'marker-mode', label = '标记模式',
    help = '开关标记模式（默认只读；开启后可写）：M 打标记 / Shift+M 下一个 /\nCtrl+Shift+M 上一个 / Del 删除 / Enter 从入点播放 / I·O 设入出点（右下角有小标）' }, function()
    set_marker_mode()
end)

-- P40（2027-01-02）：撤销 / 重做 / 保存（Ctrl+Z / Ctrl+Shift+Z / Ctrl+S；Ctrl+S 覆盖 mpv 内置截图）
register({ key = 'Ctrl+z', name = 'undo', label = '撤销',
    help = '撤销上一步（最多 50 步；只读下拦截；编辑态中禁用）' }, function() UNDO.undo() end)
register({ key = 'Ctrl+Shift+z', name = 'redo', label = '重做',
    help = '重做（只读下拦截；编辑态中禁用）' }, function() UNDO.redo_op() end)
register({ key = 'Ctrl+s', name = 'save', label = '保存',
    help = '立刻把当前标记保存到 sidecar（只读也能用）' }, function() UNDO.save() end)

for _, a in ipairs(ACTIONS) do
    local fn = HANDLERS[a.name]
    a.default_key = a.default_key or a.key
    -- a.key 是【给人看的显示串】，绝不留 nil：禁用时显示"（已禁用）"，绑定另用 a.bind_key。
    -- 之前直接把 nil 写进 a.key，任何 string.format('%s', a.key) 都会抛异常，
    -- 于是面板/帮助渲染连带死掉（用户实测：help=none 之后 F2、F10 都没反应）。
    local bind_key = eff_key(a.name, a.default_key)
    a.bind_key = bind_key
    if bind_key then
        a.key = bind_key
    elseif a.mode_only then
        a.key = '（F10 内）'      -- P39：默认态键位已清掉（写动作只在标记模式 / 面板上）
    else
        a.key = '（已禁用）'
    end
    local ok, err = true, nil
    -- 第 9 条 r46：抓手进行中，任何插件动作键也顺手把抓手放下（"任何按键都能中断"，且不丢这个键原本的功能）
    if bind_key or a.mode_only then
        local f0 = fn or function() end
        local h = function()
            if TL.drop then TL.drop('按键') end
            f0()
        end
        -- mode_only 的写动作没有默认键，但仍要注册「无键绑定名」：面板/控制栏按钮走 script-binding <脚本>/<动作名>
        if bind_key then ok, err = pcall(mp.add_key_binding, bind_key, a.name, h)
        else ok, err = pcall(mp.add_key_binding, nil, a.name, h) end
    end
    if not ok then msg.warn(string.format('绑定 %s 失败: %s', tostring(a.key), tostring(err))) end
end

mp.observe_property('mouse-pos', 'native', function(name, v)
    if UI._altfix then UI._altfix.ev_at = mp.get_time() end
    on_mouse_pos(name, v)
end)

-- 第 8 条：暂停 / 播放切换时立刻重绘 —— 暂停后 time-pos 不再变化，
-- 否则控制栏的 ▶ / ⏸ 要等下一次事件（例如按 Space 恢复）才跟着变（用户实测反馈）
mp.observe_property('pause', 'native', function(_, p)
    -- P42（2027-01-02）：编辑态下开始播放 → 自动退出编辑态（保留改动）
    if UI.edit and p == false then
        log('编辑态：开始播放 → 自动完成编辑')
        if HANDLERS['edit-commit'] then HANDLERS['edit-commit']() end
    end
    if redraw_ui then redraw_ui() end
end)

-- 窗口大小 / 全屏切换后按钮坐标会失效：尺寸一变就重算并重设鼠标区域
local last_osd = nil
mp.observe_property('osd-dimensions', 'native', function(_, d)
    local w, h = osd_size()
    if last_osd and last_osd[1] == w and last_osd[2] == h then return end
    last_osd = { w, h }
    render_panel()
    if UI.bar then render_prbar() end
    render_timeline()
    if UI.help then show_help(true) end
end)

----------------------------------------------------------------------
-- P41 修（2027-01-02）：Windows 上「单独轻点一下 Alt」→ 系统进入窗口菜单循环（SC_KEYMENU）
--   → mpv 收不到 mouse-pos 事件 → 面板/时间轴的 hover 全部停摆；再点一下 Alt 才恢复。
--   用 LuaJIT FFI 子类化 mpv 窗口的 WndProc：吞掉 Alt 的 WM_SYSKEYUP（以及 WM_SYSCHAR / SC_KEYMENU）。
--   同一 WndProc：按序跳转列表打开时截 WM_CHAR → 「直接打字就过滤」（字母/数字/标点；IME 上屏也能收到）。
----------------------------------------------------------------------
UI._altfix = UI._altfix or {}
function altfix_poll()
    local A = UI._altfix
    if not (A.hwnd and A.user32 and A.ffi) then return end
    if not (UI.panel or UI.bar) then return end
    if mp.get_time() - (A.ev_at or -100) < 0.4 then return end     -- 正常事件在流动 → 让位
    local p = A.pt
    if A.user32.GetCursorPos(p) == 0 then return end
    if A.user32.ScreenToClient(A.ffi.cast('void*', A.hwnd), p) == 0 then return end
    local x, y = tonumber(p.x), tonumber(p.y)
    if x == nil or y == nil then return end
    local last = A.last
    if last and last[1] == x and last[2] == y then return end
    A.last = { x, y }
    if A.feed then A.feed(x, y) end
end
function altfix_install(hwnd_num)
    if package.config:sub(1, 1) ~= '\\' then return end       -- 只在 Windows
    local n = tonumber(hwnd_num)
    if not n or n == 0 then return end
    local ok, ffi = pcall(require, 'ffi')
    if not ok then msg.verbose('Alt 悬停修复：没有 LuaJIT FFI，跳过'); return end
    pcall(ffi.cdef, [[
typedef struct { long x; long y; } SM_POINT;
int GetCursorPos(SM_POINT* p);
int ScreenToClient(void* hwnd, SM_POINT* p);
 ]])
    local user32 = ffi.load('user32')
    local A = UI._altfix
    if A.hwnd == n and A.timer then return end
    A.user32 = user32
    A.ffi = ffi
    A.pt = A.pt or ffi.new('SM_POINT')
    A.hwnd = n
    A.last = nil
    A.feed = A.feed or function(x, y) on_mouse_pos(nil, { x = x, y = y }) end
    if not A.timer then
        A.timer = mp.add_periodic_timer(0.06, function() altfix_poll() end)
    end
    msg.verbose(string.format('Alt 悬停修复：光标轮询已启动 (hwnd=%s)', tostring(n)))
end
if not o.altfix_off then mp.observe_property('window-id', 'native', function(_, v)
    if tonumber(v) then altfix_install(v) end
end) end

----------------------------------------------------------------------
-- 界面状态持久化（记住"是否保留浮窗"，新手不用每次重开）
----------------------------------------------------------------------

local function ui_state_path()
    local p = expand('~~home/source-markers-ui.json')
    if is_absolute(p) then return p end
    local tmp = os.getenv('TEMP') or os.getenv('TMP')
    if tmp and tmp ~= '' then return tmp .. '\\source-markers-ui.json' end
    return nil
end

local function load_ui_state()
    local p = ui_state_path()
    if not p or not file_exists(p) then return end
    local d = json_decode(read_file(p) or '')
    if type(d) == 'table' then
        if d.hint_shown ~= nil then UI.hint_shown = d.hint_shown == true end
        if d.help ~= nil then UI.help = d.help == true end
        if d.show_list ~= nil then S.show_list = d.show_list == true end
        -- P39：不再记忆 UI.mode；改读「启动默认」start_marker_mode（缺省 false = 只读启动）
        if d.start_marker_mode ~= nil then UI.start_marker_mode = d.start_marker_mode == true end
        -- 上次会话的选择优先；配置里的 panel=yes/no 只在"还没有界面状态文件"时当默认值。
        -- （原来写成"配置写了 panel=yes 就以配置为准"，结果 F2 关掉面板后下次启动又会被强开 ✗）
        if d.panel ~= nil then UI.panel = d.panel == true end
        if d.panel_min ~= nil then UI.panel_min = d.panel_min == true end   -- 第 9 条 r47
        -- 第 9 条 r48：面板自由位置（窗口像素）。窗口变小/换分辨率时由 render_panel 的 panel_clamp 拉回可见区
        if type(d.panel_pos) == 'table' and tonumber(d.panel_pos[1]) and tonumber(d.panel_pos[2]) then
            UI.panel_pos = { tonumber(d.panel_pos[1]), tonumber(d.panel_pos[2]) }
        end
        -- 第 8 条：样式 + 控制栏是否显示。旧文件没有这两个键 ⇒ 样式仍是按钮面板、
        -- 控制栏不显示，行为与升级前完全一致（用户实测过的路径不变）
        if d.style == 'prbar' or d.style == 'panel' then UI.style = d.style end
        if d.bar ~= nil then UI.bar = d.bar == true end
        if UI.bar then UI.panel = false end          -- 互斥：文件里两个都开时以控制栏为准
        -- 第 9 条 r46：时间轴的可见范围跨重启记住（只对"同一个文件"生效，换文件不继承）
        if d.tl_file and tonumber(d.tl_t0) and tonumber(d.tl_t1) then
            TL.saved = { file = tostring(d.tl_file), t0 = tonumber(d.tl_t0), t1 = tonumber(d.tl_t1) }
        end
    end
end

save_ui_state = function()
    local p = ui_state_path()
    if not p then return end
    -- 三项开关全部落盘：按钮面板 / 帮助浮窗 / 标记列表（外加「首次提示已显示」）
    write_file_atomic(p, json_encode({
        panel = UI.panel, panel_min = UI.panel_min, panel_pos = UI.panel_pos,
        help = UI.help, show_list = S.show_list, hint_shown = UI.hint_shown, start_marker_mode = UI.start_marker_mode,   -- P39：不写 mode
        style = UI.style, bar = UI.bar,
        tl_file = TL.cur_file, tl_t0 = TL.t0, tl_t1 = TL.t1,   -- 第 9 条 r46：时间轴可见范围
    }))
end

load_ui_state()

-- tl_dbg=file 时启动就打开日志文件。
-- （以前只在 script-message tl-dbg 里打开 ⇒ 配置里写 tl_dbg=file 会因为 TL.dbg_file 是 nil
--   而落到 mp.msg.info 分支，一直不出文件，看着像开关没生效。）
if tostring(o.tl_dbg or 'off') == 'file' then
    local p = expand('~~home/source-markers-dbg.log')
    if is_absolute(p) then
        TL.dbg_file = io.open(p, 'a')
        if TL.dbg_file then
            msg.info('调试输出：file -> ' .. p)
        else
            msg.warn('调试输出：无法写入 ' .. p)
        end
    else
        msg.warn('调试输出：~~home 不是真实路径，file 模式不可用')
    end
end

-- 第 9 条：启动时也按保存的样式校准内置 OSC
-- （老的 ui.json 没有 style 字段 ⇒ 默认 panel ⇒ 这里把 OSC 打开，与升级前的观感一致）
apply_osc_for_style()

----------------------------------------------------------------------
-- ①共享颜色表：只读一次（改颜色表要重启 mpv，与"改配置要重启"一致）
apply_shared_colors()
msg.info('颜色表来源：' .. COLOR_TABLE_STATE)

-- ③标记模式（P39）：不记忆当次开关；启动默认由 start_marker_mode 决定（false = 只读启动）
-- 只读启动的 notify 不在这里发：那时 file-loaded 的「已载入 N 个标记」还没出现，会被它盖掉
-- （用户 2027-01-01：改到「已载入 nnn 个标记」之后，并停久一点）⇒ 放到 file-loaded 里 load_sidecar() 之后
set_marker_mode(UI.start_marker_mode == true, true)
msg.info(string.format('标记模式：启动默认 start_marker_mode=%s（%s）；%s 开关（M 打标记 / Shift+M 下一个 / Ctrl+Shift+M 上一个 / Del 删除 / Enter 从入点播放）'
    .. '；注意：用户自定义 input.conf 的优先级更高，会盖掉这些裸键',
    tostring(UI.start_marker_mode), UI.start_marker_mode and '标记模式' or '只读', key_of('marker-mode')))

-- 脚本消息（外部工具 / 自动化测试用；与按钮、快捷键走同一批处理函数）
----------------------------------------------------------------------

local function as_bool(v)
    if v == nil or v == '' then return nil end
    if v == true or v == 'on' or v == '1' or v == 'true' or v == 'yes' then return true end
    if v == false or v == 'off' or v == '0' or v == 'false' or v == 'no' then return false end
    return nil
end

mp.register_script_message('add', function(comment) add_marker(comment) end)
mp.register_script_message('add-prompt', function()
    local fn = HANDLERS['add-prompt']
    if fn then fn() end
end)
mp.register_script_message('set-color', function(idx) set_color(idx) end)
mp.register_script_message('color', function(idx) set_color(idx) end)
mp.register_script_message('list', function(state)
    local b = as_bool(state)
    S.show_list = (b == nil) and true or b
    update_overlay()
end)
mp.register_script_message('toggle-list', toggle_list)
mp.register_script_message('next', function() step_marker(1) end)
mp.register_script_message('prev', function() step_marker(-1) end)
mp.register_script_message('goto', function(idx) goto_marker(idx) end)
mp.register_script_message('delete', delete_nearest)
mp.register_script_message('clear', clear_markers)
mp.register_script_message('edit', function(text) edit_nearest(text) end)
mp.register_script_message('export', function(path) export_to(path or S.last_export or default_export_path()) end)
mp.register_script_message('import', function(path) import_from(path) end)
mp.register_script_message('help', function(state)
    local b = as_bool(state)
    toggle_help(b)
end)
mp.register_script_message('panel', function(state)
    local b = as_bool(state)
    toggle_panel(b)
    save_ui_state()
end)
-- 模拟"点某个按钮"（与鼠标点击走同一条路径，便于自动化测试）
mp.register_script_message('click', function(name)
    local fn = HANDLERS[tostring(name or '')]
    if fn then fn() else notify('未知按钮：' .. tostring(name)) end
end)
mp.register_script_message('ui-state', function(path)
    local btns = {}
    local minx, miny, maxx, maxy = nil, nil, nil, nil
    for _, b in ipairs(PANEL_BUTTONS) do
        btns[#btns + 1] = { name = b.name, label = b.label, x = b.x, y = b.y, w = b.w, h = b.h, disabled = b.disabled == true }
        minx = math.min(minx or b.x, b.x)
        miny = math.min(miny or b.y, b.y)
        maxx = math.max(maxx or (b.x + b.w), b.x + b.w)
        maxy = math.max(maxy or (b.y + b.h), b.y + b.h)
    end
    local keys = {}
    for _, a in ipairs(ACTIONS) do
        keys[#keys + 1] = { key = a.key, name = a.name, label = a.label, help = a.help }
    end
    for _, s in ipairs(TL_KEYS) do                     -- 第 9 条 r46：时间轴三个键也报给外部工具
        keys[#keys + 1] = { key = eff_key(s.name, s.key), name = s.name, label = s.label,
                            help = '时间轴：' .. s.label }
    end
    local swatch_fg, swatch_oc = {}, {}
    for i = 0, 7 do
        local fg, oc = swatch_colors(i)
        swatch_fg[tostring(i)] = fg
        swatch_oc[tostring(i)] = oc
    end
    local function lines_of(ov)
        if not ov or ov.data == '' then return 0 end
        local n = 0
        for _ in ov.data:gmatch('\n') do n = n + 1 end
        return n + 1
    end
    local w, h = osd_size()
    local bottom_opt = tonumber(o.panel_bottom) or 0
    local payload = json_encode({
        help = UI.help, panel = UI.panel, panel_min = UI.panel_min, hover = UI.hover,
    panel_drag = UI.panel_drag,
        help_lines = lines_of(overlay_help), panel_lines = lines_of(overlay_panel),
        count = #S.markers, color = S.color, list = S.show_list,
        sidecar = S.sidecar, buttons = btns, keys = keys,
        state_file = ui_state_path(),
        osd = { w = w, h = h },
        panel_rect = (minx and { x = minx, y = miny, w = maxx - minx, h = maxy - miny }) or nil,
        panel_anchor = tostring(o.panel_anchor or 'bottom-left'),
        osc_safe_margin = (bottom_opt > 0) and bottom_opt or math.max(90, math.floor(h * 0.20)),
        swatch_fg = swatch_fg, swatch_outline = swatch_oc,
    })
    print(payload)
    -- 给了路径就同时落盘：外部工具（以及自动化测试）可以据此拿到按钮坐标与渲染出的 ASS
    if path and path ~= '' then
        local ok, err = write_file_atomic(path, json_encode({
            osd = { w = w, h = h },
            ui = json_decode(payload) or {},
            ass = { panel = overlay_panel.data or '', help = overlay_help.data or '' },
        }))
        if not ok then msg.warn('写 ui-state 失败: ' .. tostring(err)) end
    end
end)
-- ── 第 5 条：键位模板 + 冲突检查 + 查询接口 ────────────────────────────
local function key_all_known()
    local known = {}
    for _, a in ipairs(ACTIONS) do known[a.name] = true end
    for _, s in ipairs(MODE_KEYS) do known[s.name] = true end
    for _, s in ipairs(EDIT_KEYS) do known[s.name] = true end
    for _, s in ipairs(TL_KEYS) do known[s.name] = true end        -- 第 9 条 r46：时间轴三个键
    return known
end

local function write_key_template()
    local path = key_conf_write_path()
    if not path then log('键位模板：跳过（找不到可写的配置目录）') return end
    if file_exists(path) then return end                 -- 只在缺失时生成，绝不覆盖用户改过的
    ensure_dir(dir_of(path))
    local L = {}
    L[#L+1] = '# Source Markers 键位覆盖表（改完重启 mpv 生效）'
    L[#L+1] = '# 语法： <动作名> = <按键>      没写的动作用默认；写 none 表示禁用这个键'
    L[#L+1] = '# 按键写法与 mpv 一致：字母/数字原样；命名键用大写（ENTER / LEFT / DEL / ESC / F10 ...）；'
    L[#L+1] = '#                       组合键写 Ctrl+e / Shift+m / Ctrl+Shift+m / Alt+m'
    L[#L+1] = '# 也可以完全不用这个文件，改用 mpv 的 input.conf（优先级最高，会盖过本插件）：'
    L[#L+1] = '#     <你的键>  script-binding ' .. BIND_PREFIX .. '<动作名>'
    L[#L+1] = ''
    L[#L+1] = '# —— 全局快捷键 ——'
    for _, a in ipairs(ACTIONS) do
        if a.default_key then
            L[#L+1] = string.format('# %-24s = %s', a.name, a.default_key)
        else
            L[#L+1] = string.format('# %-24s = （默认无键位：仅标记模式 F10 / 面板）', a.name)
        end
    end
    L[#L+1] = ''
    L[#L+1] = '# —— 标记模式内（先按 F10 打开）——'
    for _, s in ipairs(MODE_KEYS) do
        L[#L+1] = string.format('# %-24s = %s', s.name, s.default_key or s.key)
    end
    L[#L+1] = ''
    L[#L+1] = '# —— 时间轴（Pr 风格控制栏）——'
    for _, s in ipairs(TL_KEYS) do
        L[#L+1] = string.format('# %-24s = %s', s.name, s.key)
    end
    L[#L+1] = ''
    L[#L+1] = '# —— 编辑态内（标记模式里双击盾形，或同帧按 M 进入）——'
    for _, s in ipairs(EDIT_KEYS) do
        L[#L+1] = string.format('# %-24s = %s', s.name, s.default_key or s.key)
    end
    local ok = write_file_atomic(path, table.concat(L, '\r\n') .. '\r\n')
    log('键位模板：%s（%s）', path, ok and '已生成' or '写入失败')
end

-- 收集"当前生效"的键位：动作名 -> 键（禁用则不出现）
local function key_effective_map()
    local eff, bykey = {}, {}
    local function add(name, key)
        if not key or eff[name] then return end
        eff[name] = key
        local k = key:upper()
        bykey[k] = bykey[k] or {}
        bykey[k][#bykey[k] + 1] = name
    end
    for _, a in ipairs(ACTIONS) do add(a.name, a.bind_key) end   -- P39：用 bind_key（a.key 可能是显示串）
    for _, s in ipairs(MODE_KEYS) do add(s.name, eff_key(s.name, s.default_key or s.key)) end
    for _, s in ipairs(EDIT_KEYS) do add(s.name, eff_key(s.name, s.default_key or s.key)) end
    for _, s in ipairs(TL_KEYS) do add(s.name, eff_key(s.name, s.key)) end      -- 第 9 条 r46
    return eff, bykey
end

local function check_key_conflicts()
    local errors, warns, infos = {}, {}, {}
    local known = key_all_known()
    for name in pairs(KEY_OVERRIDE) do
        if not known[name] then
            warns[#warns + 1] = string.format('键位表里的动作名 %s 不存在（这条没生效，检查拼写）', name)
        end
    end
    local eff, bykey = key_effective_map()
    for k, names in pairs(bykey) do
        if #names > 1 then
            errors[#errors + 1] = string.format('插件内部同一个键 %s 绑了多个动作：%s', k, table.concat(names, ' / '))
        end
    end
    local mine = 'input_' .. SCRIPT_NAME
    local user_set = {}
    for name, v in pairs(KEY_OVERRIDE) do
        if v ~= false and type(v) == 'string' then user_set[v:upper()] = name end
    end
    local ok, binds = pcall(mp.get_property_native, 'input-bindings')
    if ok and type(binds) == 'table' then
        local seen = {}
        for _, b in ipairs(binds) do
            local k = tostring(b.key or ''):upper()
            if k ~= '' and bykey[k] and tostring(b.section) ~= mine then
                local tag = k .. '|' .. tostring(b.section) .. '|' .. tostring(b.cmd)
                if not seen[tag] then
                    seen[tag] = true
                    local line = string.format('%s ← %s：%s', k,
                        (tostring(b.section) == 'default') and 'mpv 默认' or ('脚本 ' .. tostring(b.section)),
                        tostring(b.cmd))
                    local uname = user_set[k]
                    if uname then
                        -- 用户亲自把某个动作改到了这个键：无论对方是谁都要提醒（它会盖掉对方）
                        warns[#warns + 1] = line ..
                            string.format('  ← 你把「%s」改到了 %s，它会盖掉上面这个功能', uname, k)
                    elseif tostring(b.section) == 'default' and b.is_weak == false then
                        warns[#warns + 1] = line .. '  ← 你自己的 input.conf 优先级更高，这个键会被它盖掉'
                    elseif tostring(b.section) == 'default' then
                        infos[#infos + 1] = line .. '（本插件会盖过它）'
                    else
                        infos[#infos + 1] = line .. '（与它重叠，按各自优先级取一个）'
                    end
                end
            end
        end
    end
    KEY_CHECK = { errors = errors, warns = warns, infos = infos }
    log('键位检查：错误 %d / 警告 %d / 提示 %d', #errors, #warns, #infos)
    for _, s in ipairs(errors) do msg.warn('键位冲突（错误）：' .. s) end
    for _, s in ipairs(warns) do msg.warn('键位冲突（警告）：' .. s) end
    for _, s in ipairs(infos) do msg.verbose('键位提示：' .. s) end
    if #errors > 0 then
        notify(string.format('键位有 %d 处冲突（按 F1 看帮助 / 查日志）', #errors))
    elseif #warns > 0 then
        notify(string.format('键位有 %d 处警告，详见日志（script-message keys 可查）', #warns))
    end
end

mp.register_script_message('keys', function()
    local eff = {}
    for name, key in pairs(key_effective_map()) do eff[name] = key end
    for _, a in ipairs(ACTIONS) do if not a.key then eff[a.name] = '（已禁用）' end end
    print(json_encode({
        conf = key_conf_read_path() or '',
        effective = eff,
        errors = KEY_CHECK.errors, warns = KEY_CHECK.warns, infos = KEY_CHECK.infos,
    }))
end)
mp.register_script_message('keys-reload', function()
    KEY_OVERRIDE = {}
    load_key_overrides()
    check_key_conflicts()
    notify('键位表已重新读取（新键位要重启 mpv 才生效）')
end)

mp.register_script_message('dump', function()
    print(json_encode(export_doc()))
end)
-- 第 8 条：自动化测试钩子 —— 把控制栏的当前状态与 ASS 载荷打进日志（[v] 级），
-- 用来断言"置灰 / 高亮 / 图标朝向"这类只能看渲染结果的东西
mp.register_script_message('prbar', function()
    msg.verbose(string.format('控制栏载荷：style=%s bar=%s panel=%s in=%s out=%s',
        tostring(UI.style), tostring(UI.bar), tostring(UI.panel),
        tostring(IN_FRAME), tostring(OUT_FRAME)))
    -- 按钮命中框（自动化测试要靠它算出"点哪里"；off = 置灰、不响应点击）
    local boxes = {}
    for _, b in ipairs(PRBAR_BUTTONS) do
        boxes[#boxes + 1] = string.format('%s=%d,%d,%d,%d%s', b.act, b.x, b.y, b.w, b.h,
            b.disabled and ',off' or '')
    end
    msg.verbose('控制栏按钮：' .. table.concat(boxes, ' '))
    msg.verbose('控制栏 ASS: ' .. tostring((overlay_bar and overlay_bar.data) or ''))
end)
-- 第 8 条：命中测试钩子 —— 给一个坐标，回报它落在哪个按钮上（供自动化断言命中框的位置/不重叠）。
-- 环境不允许注入鼠标时（本机 DSH 沙箱里 SetCursorPos 直接返回 false），这是唯一能验命中框的办法。
mp.register_script_message('hit', function(x, y)
    local mx, my = tonumber(x) or -1, tonumber(y) or -1
    local hit, marks = '（无）', {}
    for _, b in ipairs(PRBAR_BUTTONS) do
        local inside = (mx >= b.x and mx <= b.x + b.w and my >= b.y and my <= b.y + b.h)
        if b.disabled then
            -- 几何上落在框里，但**点了不会有反应**（没注册鼠标区域）⇒ 报告为禁
            marks[#marks + 1] = string.format('%s=%s', b.act, inside and '禁' or '-')
        else
            marks[#marks + 1] = string.format('%s=%s', b.act, inside and 'HIT' or '-')
            if inside and hit == '（无）' then hit = b.act end
        end
    end
    msg.verbose(string.format('命中测试 %d,%d → %s ｜ %s', mx, my, hit, table.concat(marks, ' ')))
end)
-- 第 8 条：悬停"取证钩子" —— 直接指定悬停哪个按钮（自动化测试用；
-- 本机不能注入鼠标，所以"悬停提示"只能靠它验）。传空/不存在的名字 = 清空悬停。
mp.register_script_message('hover', function(name)
    local want = tostring(name or '')
    UI.hover = (want ~= '' and want ~= 'none') and want or nil
    msg.verbose(string.format('悬停设为 %s', UI.hover and tostring(UI.hover) or '（无）'))
    render_panel()
    render_prbar()
end)
-- 第 9 条：时间轴"取证钩子" —— 直接设定可见范围（自动化测试用；不给参数 = 回到整片）。
-- r46 的缩放/平移走的是同一套状态，所以它同时也是那两个功能的测试入口。
mp.register_script_message('tl', function(a, b)
    local t0, t1 = tonumber(a), tonumber(b)
    if t0 and t1 and t1 > t0 then
        TL.t0, TL.t1 = t0, t1
        log('时间轴范围设为 %.3f ~ %.3f', t0, t1)
    else
        TL.t0, TL.t1 = nil, nil
        log('时间轴范围回到整片')
    end
    render_timeline()
end)
-- 第 9 条 r47：**带夹取**的设范围钩子 —— 走 tl_set_range 真实路径（最小跨度 / 片头片尾夹取），
-- 用于验证"能缩多细"。老的 'tl' 钩子故意不夹取，方便探针摆极端状态（历史探针依赖这一点）。
mp.register_script_message('tl-set', function(a, b)
    local t0, t1 = tonumber(a), tonumber(b)
    if not (t0 and t1 and t1 >= t0) then return end
    if TL.set_range then TL.set_range(t0, t1, '探针', false) end
end)
-- 第 9 条 r48：面板位置取证 / 摆位钩子（离线断言用，与拖动共用 UI.panel_clamp 与 UI.panel_geom）
mp.register_script_message('panel-pos', function()
    local g = UI.panel_geom or {}
    log('面板几何 %s', json_encode({ x = g.x, y = g.y, w = g.w, h = g.h, min = g.min,
        osd_w = g.osd_w, osd_h = g.osd_h, panel = UI.panel, panel_min = UI.panel_min,
        pos = UI.panel_pos, anchor = o.panel_anchor }))
end)
mp.register_script_message('panel-set', function(a, b)
    local x, y = tonumber(a), tonumber(b)
    if not (x and y) then return end
    UI.panel_pos = { x, y }
    if not UI.panel then ui_set_shown('panel', true) end
    render_panel()
    local g = UI.panel_geom or {}
    log('面板位置设为 %s,%s → 实际 %s,%s（窗口 %sx%s）', tostring(x), tostring(y),
        tostring(g.x), tostring(g.y), tostring(g.osd_w), tostring(g.osd_h))
end)
-- 第 9 条 r48：面板拖动状态机取证钩子（离线断言用；不开面板只切状态，便于用 state 读回）
mp.register_script_message('panel-grab', function(a)
    local want = tostring(a or 'toggle')
    if want == 'on' then
        if not UI.panel_drag then UI.panel_grab_toggle() end
    elseif want == 'off' then
        if UI.panel_drag then UI.panel_grab_toggle() end
    elseif want == 'cancel' then
        UI.panel_grab_cancel()
    else
        UI.panel_grab_toggle()
    end
    local g = UI.panel_geom or {}
    log('面板拖动 %s → drag=%s pos=%s,%s from=%s', want, tostring(UI.panel_drag),
        tostring(g.x), tostring(g.y),
        UI.panel_drag_from and string.format('%s,%s', tostring(UI.panel_drag_from[1]),
            tostring(UI.panel_drag_from[2])) or '（无）')
end)
mp.register_script_message('state', function()
    print(json_encode({
        sidecar_enabled = o.sidecar,
        sidecar = S.sidecar,
        count = #S.markers,
        color = S.color,
        fps = get_fps(),
        time_format = o.time_format,
        panel = UI.panel,
        panel_pos = UI.panel_pos, panel_geom = UI.panel_geom,
        osd_style = UI.style,
        osd_bar = UI.bar,
        osc = mp.get_property('osc'),
        help = UI.help,
        hide_sidecar = o.hide_sidecar,
        input = input and 'mp.input' or 'fallback',
        tl_t0 = TL.t0, tl_t1 = TL.t1, tl_file = TL.cur_file,
        tl_min_frames = tonumber(o.tl_min_frames) or 40,
        tl_min_mode = o.tl_min_mode,
        tl_zoom_anchor = o.tl_zoom_anchor, tl_zoom_pull = o.tl_zoom_pull,
        tl_ov_map = o.tl_ov_map, tl_ov_pow = o.tl_ov_pow, tl_ov_k = o.tl_ov_k, tl_ov_pin = o.tl_ov_pin, tl_ov_edge = o.tl_ov_edge, tl_hit_px = o.tl_hit_px,
        tl_play_follow = o.tl_play_follow,
        tl_zoom_steps = TL.STEP and string.format('%s,%s,%s', tostring(TL.STEP.plain),
            tostring(TL.STEP.ctrl), tostring(TL.STEP.shift)) or nil,
    }))
end)

----------------------------------------------------------------------
-- 事件
----------------------------------------------------------------------

-- hr_seek=yes 时确保 mpv 打开精确 seek；用户若在 mpv.conf 里显式写了 hr-seek=no，尊重用户设置
if o.hr_seek and mp.get_property('hr-seek') ~= 'no' then mp.set_property('hr-seek', 'yes') end

mp.register_event('file-loaded', function()
    load_sidecar()
    -- P39 补（用户 2027-01-01）：只读提示放在「已载入 N 个标记」之后（否则先后无序/被盖掉），并停久一点（5 s）
    if not UI.mode and not UI.edit then
        notify('只读模式：按 F10 进入标记模式', 5)
        msg.verbose('只读启动：已 notify「只读模式：按 F10 进入标记模式」（在已载入提示之后，停 5 s）')
    end
    -- 首次使用引导：自动把帮助浮窗打开一次，并提示鼠标党可以开按钮面板
    if o.hint and not UI.hint_shown then
        UI.hint_shown = true
        save_ui_state()
        toggle_help(true)
        notify(string.format('新手提示：%s 看快捷键，%s 打开可点击的按钮面板；正文就是 Pr 里的标记名',
            key_of('help'), key_of('toggle-panel')))
        log('新手提示：%s 帮助 / %s 按钮面板（本次是首次使用，之后不再自动弹出）',
            key_of('help'), key_of('toggle-panel'))
    elseif UI.help or UI.panel or UI.bar then
        -- 从上次会话保留的状态：重新渲染一次
        render_panel()
        render_prbar()
        render_timeline()
    end
end)

-- 列表 / 面板 / 帮助可见时重绘：按时间节流，避免每帧拼 ASS 字符串。
-- 面板与帮助也必须在这里兜底：它们原先只在 file-loaded 时渲染一次，
-- 而那一刻 OSD/窗口往往尚未就绪 → 覆盖层被丢弃后就再也不出现
--（这正是「列表能记住、F2 面板记不住」的唯一机制差异）。
local last_overlay_at = 0
mp.observe_property('time-pos', 'number', function()
    if not S.show_list and not UI.panel and not UI.bar and not UI.help and not UI.mode and not UI.edit then return end
    local now = os.clock()
    if now - last_overlay_at < 0.2 then return end
    last_overlay_at = now
    if S.show_list then update_overlay() end
    if (UI.panel or UI.bar or UI.help or UI.mode or UI.edit) and redraw_ui then redraw_ui() end
end)

-- 第 9 条：时间轴**自己的**观察者，节流 0.1s（10 Hz）—— 播放头要"看起来在走"，
-- 控制栏仍用上面的 0.2s。载荷只有几十行，10 Hz 没压力。
local last_tl_at = 0
mp.observe_property('time-pos', 'number', function()
    if not (UI.bar and UI.style == 'prbar' and o.tl) then return end
    local now = os.clock()
    if now - last_tl_at < 0.05 then return end      -- 20 Hz：播放头走起来更顺（原 10 Hz 看着像卡）
    last_tl_at = now
    -- P37（2027-01-01）：播放头偏离选中标记（帧号不同）→ 自动取消选中
    if UI.tl_sel then
        local hf = frame_of(head_time())
        local mf = frame_of(UI.tl_sel.t)
        if hf and mf and hf ~= mf then
            log('时间轴·播放头偏离选中标记（帧 %d ≠ %d）→ 自动取消选中', hf, mf)
            UI.tl_sel = nil
        end
    end
    render_timeline()
end)

mp.register_event('shutdown', function()
    save_sidecar()
    save_ui_state()
end)

write_key_template()
check_key_conflicts()
msg.info(string.format('source-markers 1.2.0-alpha r62 已加载：%d 个快捷键（%s 帮助 / %s 按钮面板）；sidecar=%s（隐藏=%s）；time_format=%s；正文输入=%s',
    #ACTIONS, key_of('help'), key_of('toggle-panel'),
    tostring(o.sidecar), tostring(o.hide_sidecar), tostring(o.time_format),
    input and 'mp.input（播放器内输入框）' or 'python 兜底对话框'))
