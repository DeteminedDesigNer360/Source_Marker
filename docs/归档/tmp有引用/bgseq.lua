local cases = {
  {0, 300}, {0, 150}, {75, 225}, {150, 225}, {149, 151}, {0, 1}, {299, 300},
}
local i = 0
local function step()
  i = i + 1
  local c = cases[i]
  if not c then mp.commandv('quit') return end
  mp.msg.info(string.format('CASE %d %s %s', i, c[1], c[2]))
  mp.commandv('script-message', 'tl', tostring(c[1]), tostring(c[2]))
  mp.add_timeout(0.6, step)
end
mp.add_timeout(2.5, step)
