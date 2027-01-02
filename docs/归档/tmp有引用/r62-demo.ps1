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
# 造一个时间戳命名的 CSV 副本（导入候选列表测试；结束时删）
$tscsv = Join-Path $root 'reference\标尺素材-30s-30fps_markers_20270102-010101.csv'
Copy-Item (Join-Path $root 'reference\标尺素材-30s-30fps_markers.csv') $tscsv -Force
$msg=Join-Path $root 'tools\mpv-msg.ps1'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\r62-demo.log'
$pipe='sm-r62'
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

Start-Sleep -Milliseconds 1300
Msg 'script-message help false'
Start-Sleep -Milliseconds 250
Shot 'r62-01-brand.png'
Start-Sleep -Milliseconds 3200
Shot 'r62-02-normal-readonly.png'
State 'r62-state-01.json'

Msg 'script-message hover add'
Start-Sleep -Milliseconds 400
Shot 'r62-03-hover-add.png'
Msg 'script-message hover none'
Start-Sleep -Milliseconds 250

Msg 'script-message click undo'
Start-Sleep -Milliseconds 180
Shot 'r62-04-readonly-flash.png'
Start-Sleep -Milliseconds 600

Msg 'keypress f10'
Start-Sleep -Milliseconds 500
Shot 'r62-05-mode.png'
State 'r62-state-02.json'

Msg 'script-message hover export-prompt'
Start-Sleep -Milliseconds 400
Shot 'r62-06-hover-export.png'
Msg 'script-message hover toggle-list'
Start-Sleep -Milliseconds 400
Shot 'r62-06b-hover-togglelist.png'
Msg 'script-message hover none'
Start-Sleep -Milliseconds 250
Msg 'keypress f3'
Start-Sleep -Milliseconds 600
Shot 'r62-06c-prbar.png'

Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 250
Msg 'script-message add first'
Start-Sleep -Milliseconds 350
State 'r62-state-03.json'
Msg 'script-message click undo'
Start-Sleep -Milliseconds 400
State 'r62-state-04.json'
Msg 'script-message click redo'
Start-Sleep -Milliseconds 400
State 'r62-state-05.json'
Msg 'script-message click save'
Start-Sleep -Milliseconds 300

Msg 'script-message click goto-prompt'
Start-Sleep -Milliseconds 500
Shot 'r62-07-goto-list.png'
Msg 'keypress esc'
Start-Sleep -Milliseconds 400

Msg 'script-message tl-hit-at 3,script-message tl-hit-at 3'
Start-Sleep -Milliseconds 600
Shot 'r62-08-edit-panel.png'
State 'r62-state-06.json'
Msg 'script-message click undo'
Start-Sleep -Milliseconds 250
Msg 'keypress .'
Start-Sleep -Milliseconds 350
State 'r62-state-07.json'
Msg 'keypress enter'
Start-Sleep -Milliseconds 400
State 'r62-state-08.json'

Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 250
Msg 'keypress m'
Start-Sleep -Milliseconds 450
Msg 'keypress .'
Start-Sleep -Milliseconds 300
Msg 'keypress esc'
Start-Sleep -Milliseconds 400
State 'r62-state-09.json'

Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 250
Msg 'keypress m'
Start-Sleep -Milliseconds 450
Msg 'set_property pause no'
Start-Sleep -Milliseconds 600
Msg 'set_property pause yes'
Start-Sleep -Milliseconds 300
State 'r62-state-10.json'

Msg 'script-message click import-prompt'
Start-Sleep -Milliseconds 600
Shot 'r62-09-import-list.png'
Msg 'keypress esc'
Start-Sleep -Milliseconds 400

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
Write-Output 'r62 demo done'
