-- 不自动退出：设区间 → 可选 tl-grab → 静候外部截图（用于抓取态取证）
local t0 = tonumber(mp.get_opt('shot4-t0')) or 0
local t1 = tonumber(mp.get_opt('shot4-t1')) or -1
local gk = mp.get_opt('shot4-grab') or ''
local gu = mp.get_opt('shot4-u') or '0.5'
local dur = nil

local function wait_dur()
    dur = mp.get_property_number('duration')
    if not dur then mp.add_timeout(0.25, wait_dur) return end
    if t1 < 0 then t1 = dur end
    mp.commandv('script-message', 'tl-set', tostring(t0), tostring(t1))
end

mp.register_event('file-loaded', function()
    mp.add_timeout(0.3, wait_dur)
    if gk ~= '' then
        mp.add_timeout(1.4, function()
            mp.commandv('script-message', 'tl-grab', gk, gu)
        end)
    end
end)
