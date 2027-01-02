$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-r62.json'
if (-not (Test-Path $bk)) { if (Test-Path $ui) { Copy-Item $ui $bk -Force } }
if (Test-Path $ui) { Remove-Item $ui -Force }
$sc=Join-Path $root 'reference\标尺素材-30s-30fps.mp4.mpv-autosave.json'
$scbk=Join-Path $root '_tmp\sidecar-before-r62.json'
$hadSc = Test-Path -LiteralPath $sc
if ($hadSc -and -not (Test-Path $scbk)) { Copy-Item -LiteralPath $sc $scbk -Force }
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 500
$tscsv = Join-Path $root 'reference\标尺素材-30s-30fps_markers_20270102-010101.csv'
Copy-Item (Join-Path $root 'reference\标尺素材-30s-30fps_markers.csv') $tscsv -Force
$msg=Join-Path $root 'tools\mpv-msg.ps1'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\r62-demo2.log'
$pipe='sm-r622'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$arg='--force-window=yes --geometry=1280x720 --pause --save-position-on-quit=no --start=3 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe'); $psi.Arguments = $arg; $psi.WorkingDirectory = $pkg; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 200 | Out-Null }
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 300 | Out-Null
  Start-Sleep -Milliseconds 120
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
function State([string]$name) { Msg ('script-message ui-state ' + (Join-Path $root ('_tmp\' + $name))) }

Start-Sleep -Milliseconds 1200
Msg 'script-message help false'
Start-Sleep -Milliseconds 250
Msg 'keypress f10'
Start-Sleep -Milliseconds 500
Msg 'keypress f3'
Start-Sleep -Milliseconds 600
Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-hit-at 3,script-message tl-hit-at 3'
Start-Sleep -Milliseconds 600
Shot 'r62-08-edit-prbar.png'
State 'r62b-state-01.json'
Msg 'keypress f3'
Start-Sleep -Milliseconds 500
Shot 'r62-08b-edit-panel.png'
State 'r62b-state-02.json'
Msg 'script-message click undo'
Start-Sleep -Milliseconds 300
Msg 'keypress .'
Start-Sleep -Milliseconds 400
Shot 'r62-08c-edit-moved.png'
State 'r62b-state-03.json'
Msg 'keypress esc'
Start-Sleep -Milliseconds 500
Shot 'r62-08d-after-cancel.png'
State 'r62b-state-04.json'
# M 路线（面板样式，同帧已有标记）
Msg 'keypress f3'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 300
Msg 'keypress f3'
Start-Sleep -Milliseconds 500
Msg 'keypress m'
Start-Sleep -Milliseconds 500
Shot 'r62-08e-edit-panel-m.png'
State 'r62b-state-05.json'
Msg 'keypress .'
Start-Sleep -Milliseconds 350
Msg 'keypress enter'
Start-Sleep -Milliseconds 450
State 'r62b-state-06.json'
# 再进编辑 → 开始播放自动完成
Msg 'keypress m'
Start-Sleep -Milliseconds 450
State 'r62b-state-07.json'
Msg 'set_property pause no'
Start-Sleep -Milliseconds 700
Msg 'set_property pause yes'
Start-Sleep -Milliseconds 300
State 'r62b-state-08.json'
# 导入候选列表（panel 样式下 input.select）
Msg 'script-message click import-prompt'
Start-Sleep -Milliseconds 700
Shot 'r62-09-import-list.png'
Msg 'keypress esc'
Start-Sleep -Milliseconds 450
Msg 'script-message help true'
Start-Sleep -Milliseconds 500
Shot 'r62-10-help.png'
Msg 'script-message help false'
Start-Sleep -Milliseconds 250
Msg 'quit'
Start-Sleep -Milliseconds 900
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Remove-Item -LiteralPath $tscsv -Force -ErrorAction SilentlyContinue
if (Test-Path $bk) { Copy-Item $bk $ui -Force } else { Remove-Item $ui -Force -ErrorAction SilentlyContinue }
if ($hadSc -and (Test-Path $scbk)) { Copy-Item -LiteralPath $scbk $sc -Force } elseif (-not $hadSc) { Remove-Item -LiteralPath $sc -Force -ErrorAction SilentlyContinue }
Write-Output 'r62 demo2 done'
