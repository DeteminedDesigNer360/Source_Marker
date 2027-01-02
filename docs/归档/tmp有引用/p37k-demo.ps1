$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-p37k.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$sc=Join-Path $root 'reference\标尺素材-30s-30fps.mp4.mpv-autosave.json'
$scbk=Join-Path $root '_tmp\sidecar-before-p37k.json'
$hadSc = Test-Path -LiteralPath $sc
if ($hadSc -and -not (Test-Path $scbk)) { Copy-Item -LiteralPath $sc $scbk -Force }
$pipe='sm-p37k'
$log=Join-Path $root '_tmp\p37k-demo.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --save-position-on-quit=no --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe')
$psi.Arguments = $arg
$psi.WorkingDirectory = $pkg
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 3
$msg=Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 250 | Out-Null }
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 300 | Out-Null
  Start-Sleep -Milliseconds 150
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
Msg 'script-message clear'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-goto 0100'
Start-Sleep -Milliseconds 300
Msg 'script-message add hello'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 0500'
Start-Sleep -Milliseconds 300
Msg 'script-message add'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 1000'
Start-Sleep -Milliseconds 300
Msg 'script-message add ten'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 0200'
Start-Sleep -Milliseconds 300
Msg 'script-message add two-a'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 2.035'
Start-Sleep -Milliseconds 300
Msg 'script-message add two-b'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 3'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-sel'
Shot 'p37k-0-normal.png'
# 1) 单击盾形 @1s → 选中 + 帧精确跳转
Msg 'script-message tl-hit-at 1'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-1-click-select-1s.png'
# 2) 播放头偏离（tl-goto 1.5）→ 自动取消选中
Msg 'script-message tl-goto 1.5'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-2-deviate-autoclear.png'
# 3) 点另一个标记 @5s → 选中转移
Msg 'script-message tl-hit-at 5'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-3-transfer-5s.png'
# 4) 点刻度带空白（@3s 无标记）→ 取消选中 + 普通 seek
Msg 'script-message tl-hit-at 3'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-4-blank-clear.png'
# 5) 重叠两条（2.0 / 2.033，1px 之隔）：中点等距 → 取时间较晚
Msg 'script-message tl-hit-at 2.0 0.5'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-5-tie-later.png'
# 5b) 选中 2.033 后，点 2.0 的中心（同时也在选中者的盾形内）→ 仍归选中项
Msg 'script-message tl-hit-at 2.0'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-5b-selected-stays-top.png'
# 6) 近的优先：点 2.0 的盾形中心（此时 2.033 已被选中→选中者优先会先命中它；先清选中）
Msg 'script-message tl-hit-at 3'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-hit-at 2.0'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
# 7) 先关标记模式（F10）→ 双击同一盾形 @10s → 进编辑态并静默开标记模式
Msg 'keypress F10'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-at 10,script-message tl-hit-at 10'
Start-Sleep -Milliseconds 700
Msg 'script-message tl-sel'
Shot 'p37k-6-dbl-edit.png'
Msg 'keypress ESC'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p37k-7-after-esc.png'
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
if ($hadSc -and (Test-Path $scbk)) { Copy-Item -LiteralPath $scbk $sc -Force } elseif (-not $hadSc) { Remove-Item -LiteralPath $sc -Force -ErrorAction SilentlyContinue }
if (Test-Path $log) { $t = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8); ($t -split ([char]10) | Select-String -Pattern 'Lua error|attempt to' | Select-Object -First 5 | ForEach-Object { $_.Line }) }
Write-Output 'p37k demo done'
