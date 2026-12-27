-- tl-cgroup.lua —— C 组（最小档与拖圆）判据取证探针
-- 用法（在 mpv-player 目录下，素材用 ASCII 路径）：
--   .\mpv.exe --vo=null --no-audio --script-opts=source-markers-tl_dbg=file,tl-cgroup-scene=N \
--     --script=<本文件绝对路径> ..\reference\ref-CFR-23976-60min.mp4
-- 60 min 素材 = 3610.023 s；--vo=null 下 OSD 1280x720 ⇒ x0=112 rw=1055 p=0.5040 最窄环心距 22 px
-- abs=true 的场景用 tl-drag（绝对像素），可以拖出条外 —— 真机就是这样，tl-drag-n 会钳在 0..1
-- 场景不给 u0 时脚本按抓取端自己取环心（和真机压在圆上一致），geo 场景 34~37 就是这样读环心像素的
local opts = require 'mp.options'
-- 2026-12-27 提速：默认改为快速档（step=0.01 / settle=0.05 / pre=0.01 / tail=0.10 / warm=0.05 + 就绪门）。
-- 旧慢速档可用 --script-opts="tl-cgroup-step=0.12,tl-cgroup-settle=0.9,tl-cgroup-pre=0.35,tl-cgroup-tail=0.4,tl-cgroup-warm=1.2" 还原。
-- 注意 step 不要低于 0.01（实测 0.001 会丢步：场景 45 只走了 86 步而不是 130 步）。
local o = { scene = '1', step = 0.01, warm = 0.05, settle = 0.05, pre = 0.01, tail = 0.10 }
opts.read_options(o, 'tl-cgroup')

local S = {
    ['1'] = { t0 = 1000, t1 = 1001.6683, ph = 3000, kind = 'right', u0 = 0.27109, du = 0.007583, n = 24 },
    ['2'] = { t0 = 1000, t1 = 1001.6683, ph = 3000, kind = 'left',  u0 = 0.29194, du = -0.007583, n = 24 },
    ['3'] = { t0 = 3590, t1 = 3591.6683, ph = 3000, kind = 'right', u0 = 0.99502, du = 0.0012, n = 24 },
    ['4'] = { t0 = 20, t1 = 21.6683, ph = 3000, kind = 'left',  u0 = 0.00521, du = -0.0012, n = 24 },
    ['5'] = { t0 = 1000, t1 = 1001.6683, ph = 1000.8342, kind = 'right', u0 = 0.27109, du = 0.007583, n = 24 },
    ['6'] = { t0 = 1000, t1 = 1610, ph = 3000, kind = 'right', u0 = 0.60550, du = 0.005, n = 12 },
    ['7'] = { t0 = 1000, t1 = 1610, ph = 3000, kind = 'left',  u0 = 0.19723, du = -0.005, n = 12 },
    ['8'] = { t0 = 1000, t1 = 1001.6683, ph = 3000, kind = 'right', u0 = 0.27109, du = 0.012, n = 60 },
    -- 撞片尾后继续把鼠标拖出条外（真机行为）：tl-drag 绝对像素，x0=112 rw=1055
    ['3b'] = { t0 = 3590, t1 = 3591.6683, ph = 3000, kind = 'right', u0 = 0.99502, abs = true, xa = 1162, dx = 8, n = 24 },
    -- 撞片头后继续拖出条外
    ['4b'] = { t0 = 20, t1 = 21.6683, ph = 3000, kind = 'left',  u0 = 0.00521, abs = true, xa = 117, dx = -8, n = 24 },
    -- 从最窄档一路放大到全片，并把鼠标拖出条外 111 px（C 组 :564 的「拖到顶」）
    ['9'] = { t0 = 1000, t1 = 1001.6683, ph = 3000, kind = 'right', u0 = 0.27109, abs = true, xa = 398, dx = 8, n = 110 },
    -- 用户报的疑似遗留 bug：30 s 素材、可见范围 0~10（贴片头）、播放头 20 s，抓右环放大到撞片尾
    ['10'] = { t0 = 0, t1 = 10, ph = 20, kind = 'right', u0 = 0.28645, abs = true, xa = 414, dx = 10, n = 80 },
    -- 30 s 素材扫多种初始可见范围（播放头 20 s），找用户报的「撞片尾瞬间左环瞬移」
    ['11'] = { t0 = 15, t1 = 25, ph = 20, kind = 'right', u0 = 0.82161, abs = true, xa = 979, dx = 10, n = 60 },
    ['12'] = { t0 = 17, t1 = 21, ph = 20, kind = 'right', u0 = 0.68879, abs = true, xa = 839, dx = 10, n = 60 },
    ['13'] = { t0 = 5, t1 = 6.6683, ph = 20, kind = 'right', u0 = 0.20755, abs = true, xa = 331, dx = 10, n = 90 },
    ['14'] = { t0 = 25, t1 = 30, ph = 20, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = 10, n = 40 },
    -- P13 回归：30 min 素材、播放头 5 min、从全片抓右环一路缩小到最小档
    ['15'] = { t0 = 0, t1 = 1800, ph = 300, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -8, n = 90 },
    -- 同一场景但鼠标是「快速挪动」（每步 40 px）：验证进入同动的时机是否影响最终中心
    ['16'] = { t0 = 0, t1 = 1800, ph = 300, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -40, n = 20 },
    -- P10 侦察：贴片头抓左端往外拖（应被「anchor 冻结」锁死）
    ['17'] = { t0 = 0, t1 = 1000, ph = 3000, kind = 'left', u0 = 0.0, abs = true, xa = 112, dx = -8, n = 20 },
    -- P10 侦察：贴片尾抓右端往外拖
    ['18'] = { t0 = 2610, t1 = 3610, ph = 3000, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = 8, n = 20 },
    -- P10 侦察：中间区间抓右端一路放大到撞片尾
    ['19'] = { t0 = 1805, t1 = 2405, ph = 3000, kind = 'right', u0 = 0.7043, abs = true, xa = 855, dx = 8, n = 60 },
    -- P10 侦察：非贴边的中间区间（1000~1600）抓右端放大到撞片尾
    ['21'] = { t0 = 1000, t1 = 1600, ph = 3000, kind = 'right', u0 = 0.6051, abs = true, xa = 750, dx = 8, n = 60 },
    -- 用户 2026-11-08 报：30 min 素材、播放头 5:00、最窄档，抓左环向左（同动段方向）
    ['22'] = { t0 = 299.333, t1 = 300.667, ph = 300, kind = 'left', u0 = 0.1629, abs = true, xa = 284, dx = -8, n = 40 },
    -- 对照：同一起点抓右环向右（应放大到左端贴片头后停住）
    ['23'] = { t0 = 299.333, t1 = 300.667, ph = 300, kind = 'right', u0 = 0.5097, abs = true, xa = 650, dx = 8, n = 90 },
    -- 判别实验：l0 较大（0.3435）时鼠标出轨道之后端点还没到片尾，取消应当延后
    ['24'] = { t0 = 2000, t1 = 3400, ph = 3000, kind = 'right', u0 = 0.9639, abs = true, xa = 1129, dx = 8, n = 70 },
    -- 全片抓左端右移（想缩小）：pa 恒 0，不能被当成「贴住后外推」而取消
    ['25'] = { t0 = 0, t1 = 3610.023, ph = 1805, kind = 'left', u0 = 0.0, abs = true, xa = 112, dx = 8, n = 30 },
    -- 同上但播放头不居中（pn=0.25）：不进同动，走单动 bar_solve_px
    ['26'] = { t0 = 0, t1 = 3610.023, ph = 900, kind = 'left', u0 = 0.0, abs = true, xa = 112, dx = 8, n = 30 },
    -- 用户 r58 自述 一:1 的期望核对：全片、播放头 @5min、抓**左环**向右缩
    -- 期望（用户）：单动应表现为「左环钉在轨道左端、右环移动」
    ['28'] = { t0 = 0, t1 = 1800, ph = 300, kind = 'left', u0 = 0.0, abs = true, xa = 112, dx = 8, n = 30 },
    -- 同上但播放头 @25min（对称性参考）
    ['29'] = { t0 = 0, t1 = 1800, ph = 1500, kind = 'left', u0 = 0.0, abs = true, xa = 112, dx = 8, n = 30 },
    -- P10 侦察：贴片头抓右端缩小（不该冻）
    ['20'] = { t0 = 0, t1 = 1000, ph = 3000, kind = 'right', u0 = 0.277, abs = true, xa = 404, dx = -8, n = 20 },
    -- P17 侦察：30 min 素材、播放头 5 min、只抓右环不松手，四段往复
    -- 全长 → 最小 → 接近全长 → 最小；用户报第三次「单动切同动」时可见范围跳变
    ['27'] = { t0 = 0, t1 = 1800, ph = 300, kind = 'right', u0 = 1.0, abs = true, xa = 1167,
               phases = { { dx = -8, n = 90 }, { dx = 8, n = 75 }, { dx = -8, n = 95 } } },
    -- 用户 r58 自述 三:1（播放头 @0min，全片起手）：抓左环向右缩 / 抓右环向左缩
    ['30'] = { t0 = 0, t1 = 1800, ph = 0, kind = 'left',  u0 = 0.0, abs = true, xa = 112,  dx = 8,  n = 30 },
    ['31'] = { t0 = 0, t1 = 1800, ph = 0, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -8, n = 30 },
    -- 用户 r58 自述 四:1（播放头 @30min，全片起手）：对称性参考
    ['32'] = { t0 = 0, t1 = 1800, ph = 1800, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -8, n = 30 },
    ['33'] = { t0 = 0, t1 = 1800, ph = 1800, kind = 'left',  u0 = 0.0, abs = true, xa = 112,  dx = 8,  n = 30 },
    -- geo：不带 u0（脚本按抓取端取环心），只为读日志里的 mx / l0 / r0，用来给正式场景填 u0 与 xa
    ['34'] = { t0 = 299.3333, t1 = 300.6667, ph = 300, kind = 'right', du = 0, n = 1 },
    ['35'] = { t0 = 1499.3333, t1 = 1500.6667, ph = 1500, kind = 'right', du = 0, n = 1 },
    ['36'] = { t0 = 0, t1 = 1.3333, ph = 0, kind = 'right', du = 0, n = 1 },
    ['37'] = { t0 = 1798.6667, t1 = 1800, ph = 1800, kind = 'right', du = 0, n = 1 },
    -- r58 清单 A 组：最窄→全片（一-2 / 二-2 / 三-2 / 四-2），环心与像素取自 geo 场景 34~37
    ['38'] = { t0 = 299.3333, t1 = 300.6667, ph = 300, kind = 'right', u0 = 0.1838, abs = true, xa = 306, dx = 8, n = 120 },
    ['39'] = { t0 = 299.3333, t1 = 300.6667, ph = 300, kind = 'left',  u0 = 0.1629, abs = true, xa = 284, dx = -8, n = 120 },
    ['40'] = { t0 = 0, t1 = 1800, ph = 1500, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -8, n = 140 },
    ['41'] = { t0 = 1499.3333, t1 = 1500.6667, ph = 1500, kind = 'left',  u0 = 0.8162, abs = true, xa = 973, dx = -8, n = 120 },
    ['42'] = { t0 = 1499.3333, t1 = 1500.6667, ph = 1500, kind = 'right', u0 = 0.8371, abs = true, xa = 995, dx = 8, n = 120 },
    ['43'] = { t0 = 0, t1 = 1.3333, ph = 0, kind = 'right', u0 = 0.0209, abs = true, xa = 134, dx = 8, n = 140 },
    ['44'] = { t0 = 0, t1 = 1.3333, ph = 0, kind = 'left',  u0 = 0.0, abs = true, xa = 112, dx = -8, n = 20 },
    ['45'] = { t0 = 1798.6667, t1 = 1800, ph = 1800, kind = 'left',  u0 = 0.9791, abs = true, xa = 1145, dx = -8, n = 140 },
    ['46'] = { t0 = 1798.6667, t1 = 1800, ph = 1800, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = 8, n = 20 },
    -- E2：抓起后零位移直接松手
    ['47'] = { t0 = 0, t1 = 1800, ph = 300, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = 0, n = 0 },
    -- C-二-1 右环复现：30 s 素材、播放头 25 s、全片起手，抓右环首帧不动再向左拖
    ['48'] = { t0 = 0, t1 = 30, ph = 25, kind = 'right', u0 = 1.0, abs = true, xa = 1167,
               phases = { { dx = 0, n = 1 }, { dx = -8, n = 30 } } },
    -- 真机复现的「想跟手又钉回」：抓点略在轨道右端内侧（target<1），首帧不动（不转嫁，右端微减一帧）后左拖触发转嫁
    ['49'] = { t0 = 0, t1 = 30, ph = 25, kind = 'right', u0 = 0.9994, abs = true, xa = 1166,
               phases = { { dx = 0, n = 1 }, { dx = -8, n = 8 } } },

    -- P17 复核（2026-12-26）：30 min @15 min、区间 300~1200（右环像素在条中间 0.7929）、抓右环左拖缩窄
    -- pn=0.6667>0.5、kind=right、shrinking ⇒ 转嫁；此时 anchor(gr.r0) 不贴边，走 bar_solve_px 中心式
    ['50'] = { t0 = 300, t1 = 1200, ph = 900, kind = 'right', u0 = 0.79287, abs = true, xa = 949, dx = -8, n = 25 },
    -- P22 死区：同一场景但每帧 1 px 慢拖（小步长，累计应能过 1.5 px 门限）
    ['51'] = { t0 = 300, t1 = 1200, ph = 900, kind = 'right', u0 = 0.79287, abs = true, xa = 949, dx = -1, n = 40 },
    -- P22 死区：1~2 px 往返抖动（不该转嫁），然后真正的左拖
    ['52'] = { t0 = 300, t1 = 1200, ph = 900, kind = 'right', u0 = 0.79287, abs = true, xa = 949,
               phases = { { dx = -2, n = 1 }, { dx = 2, n = 1 }, { dx = -1, n = 1 }, { dx = 1, n = 1 }, { dx = -8, n = 15 } } },
    -- P27 验证（2026-12-27）：A-三-1 @0 s 全片抓左环向右一路缩到最小档（对照 54：同条件抓右环）
    ['53'] = { t0 = 0, t1 = 1800, ph = 0, kind = 'left',  u0 = 0.0, abs = true, xa = 112,  dx = 8,  n = 120 },
    ['54'] = { t0 = 0, t1 = 1800, ph = 0, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -8, n = 120 },
    -- P27 验证：加长到 200 帧，看左环走转嫁后能否与右环一样收到最小档 (0 ~ 1.333)
    ['55'] = { t0 = 0, t1 = 1800, ph = 0, kind = 'left',  u0 = 0.0, abs = true, xa = 112,  dx = 8,  n = 200 },
    ['56'] = { t0 = 0, t1 = 1800, ph = 0, kind = 'right', u0 = 1.0, abs = true, xa = 1167, dx = -8, n = 200 },
    -- P33 验证（2026-12-27）：30min@10min 最小区间 + 播放头 −10 帧（pn=0.25），抓右环右拖
    -- 期望：转嫁（右环像素钉住、左环向左）→ pn 0.5 进同动 → …
    ['57'] = { t0 = 599.3333, t1 = 600.6667, ph = 599.6667, kind = 'right', abs = true, xa = 478, dx = 8, n = 120 },
    -- P33 毛毛虫：30min 素材，视野 [141,1059]（eq:1 档），播放头 420（pn=0.304）
    -- 右拖 → 转嫁；反向 → 单动；再右拖 → 再转嫁 … 每节把 pn 向 0.5 推
    ['58'] = { t0 = 141, t1 = 1059, ph = 420, kind = 'right', abs = true, xa = 898,
               phases = { { dx = 8, n = 6 }, { dx = -8, n = 13 }, { dx = 8, n = 4 }, { dx = -8, n = 30 } } },
    -- P33 中途反向：同 58 起点，+48px 后直接反向 −8×45（退出转嫁 → 单动缩 → pn 0.5 进同动）
    ['59'] = { t0 = 141, t1 = 1059, ph = 420, kind = 'right', abs = true, xa = 898,
               phases = { { dx = 8, n = 6 }, { dx = -8, n = 45 } } },
}
local sc = S[o.scene]
if not sc then mp.msg.error('tl-cgroup: unknown scene ' .. tostring(o.scene)) return end

local function run()
    mp.set_property_native('pause', true)
    mp.commandv('script-message', 'tl-dbg', 'file')
    mp.commandv('script-message', 'tl-set', tostring(sc.t0), tostring(sc.t1))
    mp.set_property_number('time-pos', sc.ph)
    mp.add_timeout(tonumber(o.settle) or 0.05, function()
        mp.commandv('script-message', 'tl-dbg-mark',
            string.format('SCENE %s t0=%.4f t1=%.4f ph=%.4f kind=%s', o.scene, sc.t0, sc.t1, sc.ph, sc.kind))
        if sc.u0 then
            mp.commandv('script-message', 'tl-grab', sc.kind, string.format('%.5f', sc.u0))
        else
            mp.commandv('script-message', 'tl-grab', sc.kind)
        end
        -- phases 里每段自己的 dx 与步数，用来模拟「同一次抓取内多次改变方向」
        local phases = sc.phases or { { dx = sc.dx, n = sc.n } }
        local pi, used = 1, 0
        local u = sc.u0 or 0.5
        local x = sc.xa or 0
        local function nxt()
            local ph = phases[pi]
            if not ph then
                mp.commandv('script-message', 'tl-dbg-mark', 'SCENE END')
                mp.commandv('script-message', 'tl-drop')
                mp.add_timeout(tonumber(o.tail) or 0.10, function() mp.commandv('quit') end)
                return
            end
            if sc.abs then
                x = x + ph.dx
                mp.commandv('script-message', 'tl-drag', string.format('%.1f', x))
            else
                u = u + (ph.du or sc.du)
                mp.commandv('script-message', 'tl-drag-n', string.format('%.5f', math.max(0, math.min(1, u))))
            end
            used = used + 1
            if used >= ph.n then pi, used = pi + 1, 0 end
            mp.add_timeout(tonumber(o.step) or 0.01, nxt)
        end
        mp.add_timeout(tonumber(o.pre) or 0.01, nxt)
    end)
end
-- 就绪门（提速）：慢速模式的 1.20 s 原本兼等 container-fps 等属性就绪；
-- 实测太快（warm=0.05）时 container-fps 仍为 nil ⇒ tl_min_span() 退回 25 fps ⇒ bar_pow 变了、
-- 拖动数值与慢速模式不一致。这里先轮询等 container-fps 可读，再进 warm 等待。
local function wait_ready(t0)
    -- 与 source-markers 的 get_fps() 同一条备选链：container-fps → estimated-vf-fps → video-params/fps
    local function fps_ok()
        for _, k in ipairs({ 'container-fps', 'estimated-vf-fps', 'video-params/fps' }) do
            local f = mp.get_property_number(k)
            if f and f > 0 then return true end
        end
        return false
    end
    if (not fps_ok()) and (mp.get_time() - (t0 or mp.get_time())) < 3.0 then
        mp.add_timeout(0.02, function() wait_ready(t0 or mp.get_time()) end)
        return
    end
    mp.add_timeout(tonumber(o.warm) or 0.05, run)
end
mp.register_event('file-loaded', function() wait_ready(mp.get_time()) end)