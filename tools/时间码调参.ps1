<#
  时间码调参.ps1 —— P36 外观：时间码行「中点播放头时间戳 / 右端时间码」的 x 偏移滑块工具
  ------------------------------------------------------------------------------
  干什么：自己起一个 mpv 预览窗口（用包里的 mpv + portable_config），再弹一个小窗体，
          两个滑块分别调「中点时间戳」和「右端时间码」的 x 偏移（px）。拖动即通过 IPC
          发 script-message tl-tc-tune <mid_dx> <right_dx> → 源脚本立刻重画时间轴，
          所以拖动时 mpv 窗口里的字会实时跟着动。
  用法：  powershell -NoProfile -ExecutionPolicy Bypass -File tools\时间码调参.ps1
          可带：-Clip <素材路径>（缺省 reference\标尺素材-30s-30fps.mp4）
                -Width 1600 -Height 900 -Start 10   （预览窗口大小 / 起始秒）
                -InitMid 0 -InitRight 0              （滑块初值）
  调好后：点「复制参数」→ 剪贴板里是 tl_tc_mid_dx = … / tl_tc_right_dx = … 两行，贴回即可。
  说明：  0 = 默认位置（中点居中 / 右端贴右）。只改运行时内存值，不写进任何配置文件；
          退出时把本次预览用过的 source-markers-ui.json 还原（不污染你原来的界面状态）。
          预览 mpv 的日志写在 仓库 _tmp\sm-tc-tune-<pid>.log（里面有每次落到的绝对 x）。
#>
param(
  [string]$Clip = '',
  [int]$Width = 1600,
  [int]$Height = 900,
  [int]$Start = 10,
  [int]$InitMid = 0,
  [int]$InitRight = 0,
  [switch]$SmokeTest
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$pkg  = Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$mpv  = Join-Path $pkg 'mpv.exe'
if (-not (Test-Path -LiteralPath $mpv)) { throw "找不到 mpv：$mpv" }
if (-not $Clip) {
  $def = Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
  if (Test-Path -LiteralPath $def) { $Clip = $def } else { throw '请用 -Clip 指定预览素材（例如 reference\标尺素材-30s-30fps.mp4）' }
}
if (-not (Test-Path -LiteralPath $Clip)) { throw "找不到素材：$Clip" }

# 备份 ui.json（预览 mpv 退出时会写它）——结束时还原
$uiPath = Join-Path $pkg 'portable_config\source-markers-ui.json'
$uiBak  = Join-Path $env:TEMP ('sm-tc-tune-ui-' + $PID + '.json')
$hadUi  = Test-Path -LiteralPath $uiPath
if ($hadUi) { Copy-Item -LiteralPath $uiPath -Destination $uiBak -Force }

$pipeName = 'sm-tc-tune-' + $PID
$tmpDir = Join-Path $root '_tmp'
if (-not (Test-Path -LiteralPath $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
# 注：实测本机的 mpv 写不进 %TEMP% 下的 --log-file（文件不出现）；写仓库 _tmp\ 可以
$log = Join-Path $tmpDir ('sm-tc-tune-' + $PID + '.log')
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$arg = '--force-window=yes --geometry=' + $Width + 'x' + $Height + ' --pause --start=' + $Start + ' --input-ipc-server=\\.\pipe\' + $pipeName + ' --log-file="' + $log + '" "' + $Clip + '"'
Write-Output ("预览 mpv 启动中…  日志: " + $log)
# 用 ProcessStartInfo + UseShellExecute=false 直接 CreateProcess：
#   PowerShell 5.1 的 Start-Process 走 ShellExecute，对带 Mark-of-the-Web 的 mpv.exe 会弹
#   「打开文件 - 安全警告」模态框（会卡住工具）——直接起进程就没有这个框
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $mpv
$psi.Arguments = $arg
$psi.WorkingDirectory = $pkg
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$proc = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Milliseconds 2600

$script:closed = $false
$script:writer = $null
$script:pipe   = $null
try {
  $script:pipe = New-Object System.IO.Pipes.NamedPipeClientStream('.', $pipeName, [System.IO.Pipes.PipeDirection]::InOut)
  $script:pipe.Connect(4000)
  $script:writer = New-Object System.IO.StreamWriter($script:pipe)
  $script:writer.AutoFlush = $true
} catch {
  try { if (-not $proc.HasExited) { $proc.Kill() } } catch {}
  if ($hadUi) { Copy-Item -LiteralPath $uiBak -Destination $uiPath -Force }
  throw "连不上 mpv IPC 管道 $pipeName —— 预览 mpv 可能没起来（看 $log）"
}

function Send-Cmd([string[]]$cmdArr) {
  if ($script:closed) { return }
  try {
    $json = @{ command = $cmdArr } | ConvertTo-Json -Compress -Depth 4
    $script:writer.WriteLine($json)
  } catch {}
}

function Close-All {
  if ($script:closed) { return }
  $script:closed = $true
  try { $json = @{ command = @('quit') } | ConvertTo-Json -Compress; $script:writer.WriteLine($json) } catch {}
  Start-Sleep -Milliseconds 500
  try { $script:writer.Dispose() } catch {}
  try { $script:pipe.Dispose() } catch {}
  try { if (-not $proc.HasExited) { $proc.WaitForExit(1500) | Out-Null } } catch {}
  try { if (-not $proc.HasExited) { $proc.Kill() } } catch {}
  Start-Sleep -Milliseconds 300
  # 还原 ui.json（预览 mpv 退出时可能改写它）
  try {
    if ($hadUi -and (Test-Path -LiteralPath $uiBak)) { Copy-Item -LiteralPath $uiBak -Destination $uiPath -Force }
  } catch {}
}

# 可见范围回整片（左右端显示片头/片尾时间码，便于对比对称）→ 再送初值
Send-Cmd @('script-message', 'tl', '')
Start-Sleep -Milliseconds 300
Send-Cmd @('script-message', 'tl-tc-tune', [string]$InitMid, [string]$InitRight)
Start-Sleep -Milliseconds 500

if ($SmokeTest) {
  # 无窗体冒烟：确认 mpv 起来 + 钩子收到 + 日志落地；然后直接退出
  Start-Sleep -Milliseconds 600
  Write-Output ('SMOKE pid=' + $proc.Id + ' exited=' + $proc.HasExited)
  Close-All                       # 先退出 mpv（它的 --log-file 在退出时才落盘）
  if (Test-Path -LiteralPath $log) {
    $t = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8)
    ($t -split "`n" | Select-String -Pattern '时间码调参|tl_tc|时间轴：范围' | Select-Object -Last 6) | ForEach-Object { $_.Line.Trim() }
  } else { Write-Output ('SMOKE: 没找到日志 ' + $log) }
  Write-Output 'SMOKE DONE'
  return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = '时间码位置调参（P36 · 中点时间戳 / 右端时间码）'
$form.Size = New-Object System.Drawing.Size(580, 340)
$form.StartPosition = 'CenterScreen'
$form.TopMost = $true
$form.FormBorderStyle = 'FixedToolWindow'
$form.MaximizeBox = $false
try { $form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9) } catch {}

function New-SliderRow([int]$y, [string]$title, [int]$init) {
  $lbl = New-Object System.Windows.Forms.Label
  $lbl.Text = $title
  $lbl.Location = New-Object System.Drawing.Point(14, $y)
  $lbl.AutoSize = $true
  $tb = New-Object System.Windows.Forms.TrackBar
  $tb.Minimum = -80; $tb.Maximum = 80
  $tb.TickFrequency = 10; $tb.SmallChange = 1; $tb.LargeChange = 5
  $v0 = [Math]::Max(-80, [Math]::Min(80, $init))
  $tb.Value = $v0
  $tb.Location = New-Object System.Drawing.Point(14, ($y + 22))
  $tb.Width = 410
  $tb.Height = 40
  $val = New-Object System.Windows.Forms.Label
  $val.Text = ('{0} px' -f $v0)
  $val.Location = New-Object System.Drawing.Point(436, ($y + 32))
  $val.AutoSize = $true
  $form.Controls.Add($lbl)
  $form.Controls.Add($tb)
  $form.Controls.Add($val)
  return @{ tb = $tb; val = $val }
}
$rowMid   = New-SliderRow 12 '中点时间戳 x 偏移（px，正 = 右移；0 = 默认居中）' $InitMid
$rowRight = New-SliderRow 88 '右端时间码 x 偏移（px，正 = 右移；0 = 默认贴右）' $InitRight

$tip = New-Object System.Windows.Forms.Label
$tip.Text = '拖动滑块 → 立刻反馈到 mpv 窗口（可同时在 mpv 里缩放/改窗口大小看效果）。单格 = 1 px（方向键也可微调）。调好点「复制参数」把两行贴回。'
$tip.Location = New-Object System.Drawing.Point(14, 162)
$tip.Size = New-Object System.Drawing.Size(540, 36)
$form.Controls.Add($tip)

$status = New-Object System.Windows.Forms.Label
$status.Text = '就绪。'
$status.Location = New-Object System.Drawing.Point(14, 202)
$status.Size = New-Object System.Drawing.Size(540, 22)
$form.Controls.Add($status)

function Push-Tune {
  $m = [int]$rowMid.tb.Value
  $r = [int]$rowRight.tb.Value
  $rowMid.val.Text = ('{0} px' -f $m)
  $rowRight.val.Text = ('{0} px' -f $r)
  Send-Cmd @('script-message', 'tl-tc-tune', [string]$m, [string]$r)
  $status.Text = ('已发送：mid_dx={0}  right_dx={1}' -f $m, $r)
}

$script:timer = New-Object System.Windows.Forms.Timer
$script:timer.Interval = 80
$script:timer.Add_Tick({
  $script:timer.Stop()
  Push-Tune
})
$rowMid.tb.Add_ValueChanged({ $script:timer.Stop(); $script:timer.Start() })
$rowRight.tb.Add_ValueChanged({ $script:timer.Stop(); $script:timer.Start() })

$btnCopy = New-Object System.Windows.Forms.Button
$btnCopy.Text = '复制参数'
$btnCopy.Location = New-Object System.Drawing.Point(14, 232)
$btnCopy.Size = New-Object System.Drawing.Size(110, 30)
$btnCopy.Add_Click({
  $txt = ('tl_tc_mid_dx = {0}' -f [int]$rowMid.tb.Value) + "`r`n" + ('tl_tc_right_dx = {0}' -f [int]$rowRight.tb.Value)
  try {
    [System.Windows.Forms.Clipboard]::SetText($txt)
    $status.Text = ('已复制：' + ($txt -replace "`r`n", ' ｜ '))
  } catch { $status.Text = ('（剪贴板不可用）' + ($txt -replace "`r`n", ' ｜ ')) }
})
$form.Controls.Add($btnCopy)

$btnZero = New-Object System.Windows.Forms.Button
$btnZero.Text = '归零'
$btnZero.Location = New-Object System.Drawing.Point(134, 232)
$btnZero.Size = New-Object System.Drawing.Size(90, 30)
$btnZero.Add_Click({ $rowMid.tb.Value = 0; $rowRight.tb.Value = 0 })
$form.Controls.Add($btnZero)

$btnQuit = New-Object System.Windows.Forms.Button
$btnQuit.Text = '退出（关闭预览 mpv）'
$btnQuit.Location = New-Object System.Drawing.Point(234, 232)
$btnQuit.Size = New-Object System.Drawing.Size(180, 30)
$btnQuit.Add_Click({ $form.Close() })
$form.Controls.Add($btnQuit)

$form.Add_FormClosed({ Close-All })
$form.Add_Shown({ [void]$form.Activate() })
Push-Tune
[void]$form.ShowDialog()
Close-All
