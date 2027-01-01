#Requires -Version 5.1
<#
  win-test.ps1 —— 窗口化 mpv 的一键交互测试驱动

  为什么存在：本项目的功能几乎都在 mpv 的 OSD / 按键里，而无头环境里
  IPC keypress 对命名键（ENTER/LEFT/ESC…）常常送不进脚本。可靠的办法是：
  起一个带窗口的 mpv（cmd /c start，非阻塞）→ 用 keybd_event 发【真实按键】
  → 按 Ctrl+S 让 mpv 自己截图（含 OSD，且不会被别的窗口遮挡）
  → 收 --log-file 里的脚本行 → 按 -Expect 断言。把这一整套固化成一条命令。

  典型用法：
    pwsh -File tools\win-test.ps1 -Keys 'F10','m','m','.',']','7','ESC' `
         -ShotAfter 3 -Expect '编辑态按键 → edit-fwd1','编辑态按键 → edit-c7'
    （P39：F10 进入标记模式后，第一次 m 在播放头打标记，第二次 m 落在同帧已有标记 → 进编辑态）

  约定：
    · 素材会被复制到 _tmp（侧车/导出都落在那里，绝不动你的原素材）
    · 默认清掉 source-markers-ui.json（干净前提；用 -KeepUiState 保留）
    · 默认最大化窗口（小分辨率素材下 OSD 会挤在一起，见用户反馈）
    · 默认先按一次 F1 关掉"首次使用"自动弹出的帮助（用 -NoCloseHelp 跳过）
    · 断言失败 → 退出码 1（闸门）；成功 → 退出码 0
#>
[CmdletBinding()]
param(
    [string]$Package,
    [string]$Media,
    [string[]]$Keys = @(),
    [int]$WaitMs = 1400,
    [int[]]$ShotAfter = @(),
    [string[]]$Expect = @(),
    [string[]]$NotExpect = @(),
    [switch]$NoCloseHelp,
    [switch]$NoMaximize,
    [switch]$KeepUiState,
    [switch]$KeepTmp,
    [switch]$RetryFailedKeys,
    [int]$StartupSec = 10,
    # 第 8 条：鼠标点击（每项写成 x,y，窗口客户区坐标）；用于验证 OSD 按钮的命中框
    [string[]]$ClickAt = @()
)
$ErrorActionPreference = 'Stop'
$NL = [char]10

# powershell -File 传数组参数时会被合成一个字符串（实测 'F10','m' → "F10,m"），
# 所以兼容三种写法：真数组 / 空格分隔的字符串（-Keys）/ 竖线分隔（-Expect）。
if ($Keys.Count -eq 1 -and $Keys[0] -match '\s') { $Keys = @($Keys[0] -split '\s+' | Where-Object { $_ -ne '' }) }
if ($Expect.Count -eq 1 -and $Expect[0] -match '\|') { $Expect = @($Expect[0] -split '\|') }
if ($NotExpect.Count -eq 1 -and $NotExpect[0] -match '\|') { $NotExpect = @($NotExpect[0] -split '\|') }
if ($ShotAfter.Count -eq 1 -and ([string]$ShotAfter[0]) -match ',') {
    $ShotAfter = @(([string]$ShotAfter[0]) -split ',' | ForEach-Object { [int]$_ })
}
# 同上：-ClickAt 'x,y x,y' 也要能拆开（-File 传参会把数组合成一个字符串）
if ($ClickAt.Count -eq 1 -and ([string]$ClickAt[0]) -match '\s') {
    $ClickAt = @(([string]$ClickAt[0]) -split '\s+' | Where-Object { $_ -ne '' })
}

function Say([string]$m) { Write-Output ('  ' + $m) }

# ---------- 定位工作区 / 包 / 素材 ----------
$work = Split-Path -Parent $PSScriptRoot
if (-not $Package) {
    $Package = (Get-ChildItem $work -Directory -Filter 'source-marker-united-*' |
                Sort-Object Name | Select-Object -Last 1).FullName
}
$exe = Join-Path $Package 'mpv-player\mpv.exe'
if (-not (Test-Path $exe)) { throw "找不到 mpv：$exe" }
$tmp = Join-Path $work '_tmp'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

if (-not $Media) {
    $Media = (Get-ChildItem (Join-Path $work '参考视频') -File -Filter '*.mp4' |
              Select-Object -First 1).FullName
}
if (-not (Test-Path $Media)) { throw "找不到素材：$Media" }

Say ('包：' + (Split-Path $Package -Leaf))
Say ('素材：' + (Split-Path $Media -Leaf))

# ---------- 干净前提 ----------
if (-not $KeepUiState) {
    Get-ChildItem $Package -Recurse -File -Force -Filter 'source-markers-ui.json' -ErrorAction SilentlyContinue |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; Say '已清 ui.json（干净前提）' }
}
Get-ChildItem $tmp -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in '.png', '.log', '.json' } |
    Remove-Item -Force -ErrorAction SilentlyContinue
Copy-Item $Media (Join-Path $tmp (Split-Path $Media -Leaf)) -Force
# 素材旁边若已有标记文件（导出 json/csv、mpv 侧车），一并复制过去 —— 否则 mpv 起来时
# 看不到任何标记，"跳转类"测试就无从谈起（_tmp 开跑前被整体清过，预置也没用）。
$srcDir = Split-Path $Media -Parent
if ($srcDir) {
    $stem0 = [System.IO.Path]::GetFileNameWithoutExtension($Media)
    # 注意：不能写 @($stem0 + '_a.json', $stem0 + '_b.csv') —— PowerShell 里逗号优先级高于 +，
    # 那会变成"字符串 + 数组"，拼出一个不存在的怪名字（本会话踩到，导致标记一个都没复制过去）。
    foreach ($suf in @('_markers.json', '_markers.csv', '.mpv-autosave.json')) {
        $pat = $stem0 + $suf
        $sp = Join-Path $srcDir $pat
        if (Test-Path -LiteralPath $sp) {
            Copy-Item -LiteralPath $sp (Join-Path $tmp $pat) -Force
            Say ('  连同标记文件一起复制：' + $pat)
        }
    }
}
$clip = (Get-ChildItem $tmp -File -Filter '*.mp4' | Select-Object -First 1).FullName
$stem = [System.IO.Path]::GetFileNameWithoutExtension($clip)
$log  = Join-Path $tmp 'mpv.log'
if (Test-Path $log) { Remove-Item $log -Force }

Get-Process -Name mpv,mpv.exe,mpv.com -ErrorAction SilentlyContinue |
    ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue } catch {} }
Start-Sleep -Milliseconds 800

# ---------- Win32 按键（P/Invoke；不用 COM 的 WScript.Shell —— 那玩意儿会挂死） ----------
Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
$cs = @"
using System;
using System.Runtime.InteropServices;
public class WinTestKeys {
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  public static void Down(byte vk, bool ext){ keybd_event(vk, 0, ext ? 1u : 0u, UIntPtr.Zero); }
  public static void Up(byte vk, bool ext){ keybd_event(vk, 0, ext ? 3u : 2u, UIntPtr.Zero); }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT p);
  // 客户区(0,0) 在屏幕上的位置 —— OSD 坐标是"客户区坐标"，鼠标要用"屏幕坐标"
  public static int[] ClientOrigin(IntPtr hWnd) {
      POINT p; p.X = 0; p.Y = 0;
      ClientToScreen(hWnd, ref p);
      return new int[] { p.X, p.Y };
  }
  // 真鼠标点击：先 SetCursorPos（会自带一次 WM_MOUSEMOVE，mpv 才会更新 mouse-pos 并按命中框路由），
  // 再补一个 MOUSEEVENTF_MOVE，最后左键按下/抬起。
  public static void ClickAt(int x, int y) {
      SetCursorPos(x, y);
      System.Threading.Thread.Sleep(150);
      mouse_event(0x0001u, 0, 0, 0, UIntPtr.Zero);
      System.Threading.Thread.Sleep(100);
      mouse_event(0x0002u, 0, 0, 0, UIntPtr.Zero);
      System.Threading.Thread.Sleep(80);
      mouse_event(0x0004u, 0, 0, 0, UIntPtr.Zero);
  }
}
"@
try { Add-Type -TypeDefinition $cs -ErrorAction Stop } catch { }

function Resolve-Key([string]$token) {
    $mods = New-Object System.Collections.ArrayList
    $k = $token
    while ($true) {
        if ($k -match '^(?i)(Ctrl|Control)\+(.+)$') { [void]$mods.Add([byte]0x11); $k = $Matches[2]; continue }
        # 注意：这里必须写成两个捕获组，与 Ctrl/Alt 两条同构 —— 只写一个组时 $Matches[2] 是 $null，
        # 会把 $k 赋成空值，下一行 $k.ToUpper() 直接抛异常（本会话 Shift+n / Shift+m 两次踩到）。
        if ($k -match '^(?i)(Shift)\+(.+)$')     { [void]$mods.Add([byte]0x10); $k = $Matches[2]; continue }
        if ($k -match '^(?i)(Alt)\+(.+)$')         { [void]$mods.Add([byte]0x12); $k = $Matches[2]; continue }
        break
    }
    # 方向键 / DEL / HOME / END / INS / PGUP / PGDN 是"扩展键"，注入时必须带
    # KEYEVENTF_EXTENDEDKEY(0x1)，否则 mpv 收到的不是同一个键 —— 本会话就因为这个
    # 误判过"方向键在 mpv 里被默认绑定占住"（其实是我的注入错了）。
    $named = @{
        'F1'=0x70;'F2'=0x71;'F3'=0x72;'F10'=0x79;'F11'=0x7A;'F12'=0x7B;
        'ENTER'=0x0D;'ESC'=0x1B;'TAB'=0x09;'SPACE'=0x20;'BACKSPACE'=0x08
    }
    $ext = @{ 'LEFT'=0x25;'UP'=0x26;'RIGHT'=0x27;'DOWN'=0x28;'DEL'=0x2E;'HOME'=0x24;'END'=0x23;'INS'=0x2D;'PGUP'=0x21;'PGDN'=0x22 }
    $up = $k.ToUpper()
    if ($named.ContainsKey($up)) { return @{ Mods = $mods; Vk = [byte]$named[$up]; Ext = $false } }
    if ($ext.ContainsKey($up))   { return @{ Mods = $mods; Vk = [byte]$ext[$up];   Ext = $true  } }
    if ($k.Length -eq 1) {
        $c = $k.ToUpper()
        if ($c -match '^[A-Z0-9]$') { return @{ Mods = $mods; Vk = [byte][int][char]$c; Ext = $false } }
        $punct = @{ ','=0xBC; '.'=0xBE; '/'=0xBF; ';'=0xBA; '['=0xDB; ']'=0xDD; '\'=0xDC; '-'=0xBD; '='=0xBB }
        if ($punct.ContainsKey($k)) { return @{ Mods = $mods; Vk = [byte]$punct[$k]; Ext = $false } }
    }
    return $null
}

# ---------- 起 mpv（cmd /c start 非阻塞；Start-Process 起 GUI 会挂） ----------
$argLine = '--force-window=yes --keep-open=yes --pause=yes --msg-level=all=v ' +
           '--screenshot-format=png --screenshot-dir="' + $tmp + '" --log-file="' + $log + '" "' + $clip + '"'
Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c start "" "' + $exe + '" ' + $argLine) -NoNewWindow
Say ('已发出启动命令（等 ' + $StartupSec + ' 秒）...')
Start-Sleep -Seconds $StartupSec

$proc = Get-Process -Name mpv,mpv.exe,mpv.com -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { throw 'mpv 没起来（看 _tmp\mpv.log）' }
$h = $proc.MainWindowHandle
Say ('mpv pid=' + $proc.Id + ' hwnd=' + $h)
if ($h -eq 0) { Start-Sleep -Seconds 3; $proc.Refresh(); $h = $proc.MainWindowHandle }

if (-not $NoMaximize) { [WinTestKeys]::ShowWindow($h, 3) | Out-Null; Start-Sleep -Milliseconds 700; Say '窗口已最大化' }
[WinTestKeys]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 800

# 只数"动作行"：日志会因为帮助重绘等无关原因增长，用总行数会误判（本会话踩过）
trap {
    Write-Output ('  ! 出错，正在收场：' + $_.Exception.Message)
    Write-Output ('    位置：' + $_.InvocationInfo.PositionMessage)
    Write-Output ('    调用栈：' + ($_.ScriptStackTrace -replace "`r?`n", ' | '))
    Get-Process -Name mpv,mpv.exe,mpv.com -ErrorAction SilentlyContinue |
        ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue } catch {} }
    exit 2
}

function Log-Lines {
    if (-not (Test-Path $log)) { return 0 }
    (Get-Content $log -Encoding UTF8 -ErrorAction SilentlyContinue |
     Select-String -Pattern '按键 →|已加标记|进入编辑态|已把|已载入|导出 CSV|绑定失败|标记模式绑定|键位覆盖表|键位检查|键位模板|设置入点|设置出点|清除出入点|从入点播放|到达出点|区间已解除|跳到 |next 计算|prev 计算|控制栏点击|控制栏：转到' |
     Measure-Object).Count
}
function Script-Lines { if (Test-Path $log) { Get-Content $log -Encoding UTF8 -ErrorAction SilentlyContinue | Select-String -Pattern '\[source_markers\]' | ForEach-Object { $_.Line } } }

function Send-One([string]$token) {
    $spec = Resolve-Key $token
    if (-not $spec) { throw ('不认识这个键：' + $token) }
    [WinTestKeys]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 250
    $ex = [bool]$spec.Ext
    foreach ($m in $spec.Mods) { [WinTestKeys]::Down($m, $false); Start-Sleep -Milliseconds 40 }
    [WinTestKeys]::Down($spec.Vk, $ex); Start-Sleep -Milliseconds 90; [WinTestKeys]::Up($spec.Vk, $ex)
    Start-Sleep -Milliseconds 40
    for ($i = $spec.Mods.Count - 1; $i -ge 0; $i--) { [WinTestKeys]::Up($spec.Mods[$i], $false) }
}

function Send-Click([string]$spec) {
    if ($spec -notmatch '^\s*(-?\d+)\s*,\s*(-?\d+)\s*$') { throw ('点击坐标要写成 x,y：' + $spec) }
    $cx = [int]$Matches[1]; $cy = [int]$Matches[2]
    # -ClickAt 用的是【客户区坐标】（与插件日志"控制栏按钮框"同一坐标系）⇒ 换算成屏幕坐标
    $org = [WinTestKeys]::ClientOrigin($h)
    $sx = $cx + $org[0]; $sy = $cy + $org[1]
    [WinTestKeys]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 250
    [WinTestKeys]::ClickAt($sx, $sy)
    Say ('  → 点击 客户区(' + $cx + ',' + $cy + ')，屏幕(' + $sx + ',' + $sy + ')，客户区原点(' + $org[0] + ',' + $org[1] + ')')
}

$shots = New-Object System.Collections.ArrayList
function Shoot([string]$label, [string]$how = 'Ctrl+S') {
    $before = @(Get-ChildItem $tmp -File -Filter 'mpv-shot*.png' -ErrorAction SilentlyContinue |
                ForEach-Object { $_.Name })
    Send-One $how
    Start-Sleep -Seconds 2
    $new = @(Get-ChildItem $tmp -File -Filter 'mpv-shot*.png' -ErrorAction SilentlyContinue |
             Where-Object { $before -notcontains $_.Name })
    if ($new.Count -eq 0) { Say ('⚠ 截图没产出（' + $label + '）'); return }
    $src = $new | Sort-Object Name | Select-Object -Last 1
    $dst = Join-Path $tmp ('shot-' + $shots.Count.ToString('00') + '-' + $label + '.png')
    Move-Item -LiteralPath $src.FullName -Destination $dst -Force
    [void]$shots.Add($dst)
    Say ('截图：' + (Split-Path $dst -Leaf) + '  (' + (Get-Item $dst).Length + ' B)')
}

# ---------- 关掉"首次使用"自动弹出的帮助 ----------
if (-not $NoCloseHelp) { Send-One 'F1'; Start-Sleep -Seconds 1; Say '已按 F1（关首次帮助）' }

# ---------- 逐个发键 ----------
$idx = 0
foreach ($k in $Keys) {
    $idx++
    $n0 = Log-Lines
    Send-One $k
    Start-Sleep -Milliseconds $WaitMs
    $n1 = Log-Lines
    $note = ''
    if ($n1 -le $n0) {
        $note = '（动作行没增长）'
        if ($RetryFailedKeys) {
            Say ('第 ' + $idx + ' 键 ' + $k + ' 无反应，重试一次')
            Send-One $k; Start-Sleep -Milliseconds $WaitMs
            $n1 = Log-Lines
            $note = '（重试后 ' + ($(if ($n1 -gt $n0) { '有增长' } else { '仍无增长' })) + '）'
        }
    }
    Say ('第 ' + $idx + ' 键 ' + (("$k") -as [string]).PadRight(8) + ' 日志 ' + $n0 + ' → ' + $n1 + ' ' + $note)
    if ($ShotAfter -contains $idx) { Shoot ('after-' + ($k -replace '[^A-Za-z0-9]', '')) }
}

# ---------- 鼠标点击（第 8 条：控制栏按钮的命中框） ----------
$ci = 0
foreach ($c in $ClickAt) {
    $ci++
    $n0 = Log-Lines
    Send-Click $c
    Start-Sleep -Milliseconds $WaitMs
    $n1 = Log-Lines
    $note = ''
    if ($n1 -le $n0) { $note = '（动作行没增长）' }
    Say ('第 ' + $ci + ' 次点击 ' + (("$c") -as [string]).PadRight(10) + ' 日志 ' + $n0 + ' → ' + $n1 + ' ' + $note)
}

# ---------- 收尾截图 + 侧车 ----------
Shoot 'final'
$side = Join-Path $tmp ($stem + '.mpv-autosave.json')
Say '--- 侧车 ---'
if (Test-Path -LiteralPath $side) { Say ([System.IO.File]::ReadAllText($side)) } else { Say '(无侧车)' }

# ---------- 收日志 ----------
Say '--- 脚本日志（只列动作行）---'
$acts = Script-Lines | Select-String -Pattern '标记模式按键|编辑态按键|已加标记|进入编辑态|退出|移动|颜色|导出|载入|绑定'
$allScript = Script-Lines          # 断言在【全部】脚本行里找（actions 只是给人看的摘要）
foreach ($a in $acts) { Say ($a.ToString().Trim()) }

# ---------- 断言（闸门） ----------
$fails = New-Object System.Collections.ArrayList
foreach ($pat in $Expect) {
    $hit = $allScript | Select-String -Pattern ([regex]::Escape($pat)) | Select-Object -First 1
    if ($hit) { Say ('✓ 命中：' + $pat) } else { [void]$fails.Add($pat); Say ('✗ 未命中：' + $pat) }
}

# ---------- 反向断言：这些必须【不】出现 ----------
foreach ($pat in $NotExpect) {
    $hit = $allScript | Select-String -Pattern ([regex]::Escape($pat)) | Select-Object -First 1
    if ($hit) { [void]$fails.Add('(不该出现) ' + $pat); Say ('✗ 不该出现却出现：' + $pat) }
    else { Say ('✓ 确认未出现：' + $pat) }
}

# ---------- 清理 ----------
Get-Process -Name mpv,mpv.exe,mpv.com -ErrorAction SilentlyContinue |
    ForEach-Object { try { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue } catch {} }
Start-Sleep -Milliseconds 600
Say ('截图共 ' + $shots.Count + ' 张，在 ' + $tmp)
if (-not $KeepTmp) {
    Get-ChildItem $tmp -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -eq '.mp4' } | Remove-Item -Force -ErrorAction SilentlyContinue
}
if ($fails.Count -gt 0) {
    Say ('❌ 断言失败 ' + $fails.Count + ' 条')
    exit 1
}
Say '✅ 全部通过'
exit 0