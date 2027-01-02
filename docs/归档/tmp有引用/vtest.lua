-- 中点时间码字重试验：每张三行（\N 竖排，字号统一避免错行）
local BLUE = '&HEB8C2D&'
local rows = {
  { 'bord0 纯蓝（基准）',        '\\bord0\\3c' .. BLUE },
  { 'bord0.5 蓝描边',            '\\bord0.5\\3c' .. BLUE },
  { 'bord1 蓝描边',              '\\bord1\\3c' .. BLUE },
  { 'bord1 蓝描边+半透明描边',    '\\bord1\\3c' .. BLUE .. '\\3a&H80&' },
  { '\\b1 粗体 bord0 纯蓝',       '\\b1\\bord0\\3c' .. BLUE },
  { 'bord1.5 蓝描边',            '\\bord1.5\\3c' .. BLUE },
  { 'bord1 蓝描边+\\be0.5 模糊',    '\\bord1\\3c' .. BLUE .. '\\be0.5' },
  { '\\b1 粗体+bord1 蓝描边',      '\\b1\\bord1\\3c' .. BLUE },
}
local function make(fs, with_label, x)
  local parts = { string.format('{\\an7\\pos(%d,40)\\fs%d\\1c%s}', x, fs, BLUE) }
  for i, r in ipairs(rows) do
    local label = with_label and ('   ' .. r[1]) or ''
    parts[#parts + 1] = string.format('{\\r\\fs%d\\1c%s%s}00:00:01:00%s', fs, BLUE, r[2], label)
    if i < #rows then parts[#parts + 1] = '\\N' end
  end
  return table.concat(parts)
end
local o1 = mp.create_osd_overlay('ass-events'); o1.res_x, o1.res_y = 1600, 900; o1.data = make(18, true, 40); o1.z = 60
local o2 = mp.create_osd_overlay('ass-events'); o2.res_x, o2.res_y = 1600, 900; o2.data = make(36, false, 620); o2.z = 61
local function show() o1:update(); o2:update() end
mp.add_timeout(1.0, show)
mp.add_periodic_timer(1.0, show)
