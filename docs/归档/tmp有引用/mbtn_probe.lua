local log_path = "C:/Users/Frisk/Documents/Source_Marker_United/_tmp/mbtn-probe.log"
local function log(s)
    local f = io.open(log_path, "a")
    if f then f:write(string.format("[%.3f] %s\n", mp.get_time(), s)); f:close() end
end
-- input section 方式（与插件 set_mouse_area 同用法）
mp.commandv("define-section", "probe_sec",
    "mbtn_left script-binding probe-s-left\n" ..
    "Alt+MBTN_LEFT script-binding probe-s-altleft\n" ..
    "Ctrl+MBTN_LEFT script-binding probe-s-ctrlleft\n" ..
    "Shift+MBTN_LEFT script-binding probe-s-shiftleft\n" ..
    "mbtn_left_dbl script-binding probe-s-dbl\n" ..
    "Alt+MBTN_LEFT_DBL script-binding probe-s-altdbl\n" ..
    "wheel_up script-binding probe-s-wheelup\n" ..
    "Alt+WHEEL_UP script-binding probe-s-altwheelup\n" ..
    "Ctrl+WHEEL_UP script-binding probe-s-ctrlwheelup", "force")
mp.commandv("enable-section", "probe_sec")
for _, nm in ipairs({"left","altleft","ctrlleft","shiftleft","dbl","altdbl","wheelup","altwheelup","ctrlwheelup"}) do
    mp.add_key_binding(nil, "probe-s-" .. nm, function() log("FIRED section " .. nm) end)
end
-- 全局绑定（对照）
for _, k in ipairs({"mbtn_left","Alt+MBTN_LEFT","Ctrl+MBTN_LEFT"}) do
    mp.add_key_binding(k, "probe-g-" .. k:gsub("[^%w]",""), function() log("FIRED global " .. k) end)
end
mp.set_mouse_area(50, 50, 350, 250, "probe_sec")
log("probe3 loaded")
