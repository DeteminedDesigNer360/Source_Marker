local OUT = 'C:/Users/Frisk/Documents/Source_Marker_United/_tmp/probe-metrics.txt'

local function dump(tag)
    local w, h = mp.get_osd_size()
    local hidpi = mp.get_property_number('display-hidpi-scale') or 1
    local scale = math.max(0.8, math.min(1.5, h / 1080))
    local icon = math.max(10, math.floor(22 * scale + 0.5))
    local pad = math.max(4, math.floor(9 * scale + 0.5))
    local gap = math.max(2, math.floor(4 * scale + 0.5))
    local bpad = math.max(4, math.floor(7 * scale + 0.5))
    local cell = icon + 2 * pad
    local bar_h = cell + 2 * bpad
    local font = math.max(14, math.min(26, math.floor(h * 0.026 + 0.5)))
    local cr = math.max(3, math.floor(3.6 * scale + 0.5))
    local minpx = 27
    local line = string.format(
        '%s osd=%dx%d hidpi=%.3f | scale=%.3f icon=%d pad=%d cell=%d bar_h=%d ui_font=%d cr=%d min_px=%d | logical: font=%.1f cr=%.1f min=%0.1f',
        tag, w, h, hidpi, scale, icon, pad, cell, bar_h, font, cr, minpx,
        font / hidpi, cr / hidpi, minpx / hidpi)
    local f = io.open(OUT, 'a')
    if f then f:write(line .. '\n') f:close() end
end

mp.register_event('file-loaded', function() dump('file-loaded') end)
mp.add_timeout(2.0, function() dump('t2') mp.commandv('quit') end)
