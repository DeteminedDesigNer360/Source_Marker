local unpack_ = table.unpack or unpack
local script = {
  {'tl', '75', '225'},
  {'tl-dbg-mark', 'A-grab-right'},
  {'tl-grab', 'right'},
  {'tl-drag', '720'},
  {'tl-drag', '740'},
  {'tl-drag', '760'},
  {'tl', '149', '151'},
  {'tl-dbg-mark', 'B-narrow-grab-right'},
  {'tl-grab', 'right'},
  {'tl-drag', '520'},
  {'tl-drag', '540'},
  {'tl', '0', '300'},
  {'tl-dbg-mark', 'C-full-grab-left'},
  {'tl-grab', 'left'},
  {'tl-drag', '200'},
  {'tl-drag', '300'},
}
local i = 0
local function step()
  i = i + 1
  local c = script[i]
  if not c then mp.commandv('quit') return end
  mp.msg.info('STEP ' .. i .. ' ' .. table.concat(c, ' '))
  local args = {'script-message'}
  for k = 1, #c do args[#args + 1] = c[k] end
  mp.commandv(unpack_(args))
  mp.add_timeout(0.45, step)
end
mp.add_timeout(2.5, step)
