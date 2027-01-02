local utils = require 'mp.utils'
local out = "C:/Users/Frisk/Documents/Source_Marker_United/_tmp/readdir-probe.log"
local function log(s) local f=io.open(out,'a') if f then f:write(s.."\n") f:close() end end
log("has readdir=" .. tostring(type(utils.readdir)) .. " file_info=" .. tostring(type(utils.file_info)))
local dir = "C:/Users/Frisk/Documents/Source_Marker_United/reference"
local ok, list = pcall(utils.readdir, dir, "files")
log("pcall ok=" .. tostring(ok) .. " type=" .. tostring(type(list)))
if type(list) == "table" then
    local n = 0
    for _, name in ipairs(list) do
        if name:lower():match("%.csv$") then
            n = n + 1
            if n <= 6 then log("  " .. name) end
        end
    end
    log("total entries " .. #list .. " csv " .. n)
    local fi = utils.file_info(dir .. "/" .. list[1])
    if fi then for k, v in pairs(fi) do log("  fi." .. tostring(k) .. "=" .. tostring(v)) end end
end
log("done")
