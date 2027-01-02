local OUT = 'C:/Users/Frisk/Documents/Source_Marker_United/_tmp/probe-osd.txt'

local function n(k)
    local v = mp.get_property_number(k)
    if v == nil then return -1 end
    return v
end

local function dump(tag)
    local ow, oh = mp.get_osd_size()
    local line = string.format(
        '%s osd_size=%dx%d prop_osd=%dx%d win=%dx%d hidpi=%.4f osd_scale=%.4f by_win=%s screen=%dx%d',
        tag, ow, oh,
        n('osd-width'), n('osd-height'),
        n('window-width'), n('window-height'),
        n('display-hidpi-scale'),
        n('osd-scale'),
        tostring(mp.get_property('osd-scale-by-window')),
        n('screen-width'), n('screen-height'))
    print(line)
    local f = io.open(OUT, 'a')
    if f then f:write(line .. '\n') f:close() end
end

mp.register_event('file-loaded', function() dump('loaded') end)
mp.add_timeout(2.5, function() dump('t2.5') mp.commandv('quit') end)
