-- probe-pan.lua —— 最小检查：tl_pan 改「固定像素 dur/(rw·k)」+ 方向对调
local steps = {
  { { 'script-message', 'tl-set', '600', '900' }, 'tl-set 600 900' },
  { { 'script-message', 'state' }, 'A' },
  { { 'script-binding', 'tl-wheel-Altwheelup' }, 'Alt+wheel_up #1' },
  { { 'script-message', 'state' }, 'B' },
  { { 'script-binding', 'tl-wheel-Altwheelup' }, 'Alt+wheel_up #2' },
  { { 'script-message', 'state' }, 'C' },
  { { 'script-binding', 'tl-wheel-Altwheeldown' }, 'Alt+wheel_down' },
  { { 'script-message', 'state' }, 'D' },
  { { 'script-binding', 'tl-wheel-ShiftAltwheelup' }, 'Shift+Alt+wheel_up' },
  { { 'script-message', 'state' }, 'E' },
  { { 'script-binding', 'tl-wheel-ShiftAltwheeldown' }, 'Shift+Alt+wheel_down' },
  { { 'script-message', 'state' }, 'F' },
  { { 'script-binding', 'tl-pan-left' }, 'tl-pan-left (键盘/动作)' },
  { { 'script-message', 'state' }, 'G' },
  { { 'script-message', 'tl-set', '0', '300' }, 'tl-set 0 300' },
  { { 'script-binding', 'tl-wheel-Altwheeldown' }, 'Alt+wheel_down @t0=0 (应钳住)' },
  { { 'script-message', 'state' }, 'H' },
  { { 'script-message', 'tl-set', '0', '1800' }, 'tl-set 0 1800 (全片)' },
  { { 'script-binding', 'tl-wheel-Altwheelup' }, 'Alt+wheel_up @全片 (应不动)' },
  { { 'script-message', 'state' }, 'I' },
}
local i = 0
local function step()
  i = i + 1
  local st = steps[i]
  if not st then
    mp.msg.warn('PANPROBE END')
    mp.add_timeout(0.4, function() mp.commandv('quit') end)
    return
  end
  mp.msg.warn('PANPROBE step ' .. st[2])
  mp.commandv(unpack(st[1]))
  mp.add_timeout(0.45, step)
end
mp.register_event('file-loaded', function()
  mp.set_property_native('pause', true)
  mp.add_timeout(1.2, step)
end)