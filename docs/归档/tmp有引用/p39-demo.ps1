$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-p39.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$sc=Join-Path $root 'reference\标尺素材-30s-30fps.mp4.mpv-autosave.json'
$scbk=Join-Path $root '_tmp\sidecar-before-p39.json'
$hadSc = Test-Path -LiteralPath $sc
if ($hadSc -and -not (Test-Path $scbk)) { Copy-Item -LiteralPath $sc $scbk -Force }
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 500
$msg=Join-Path $root 'tools\mpv-msg.ps1'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\p39-demo.log'
$pipe='sm-p39'
function Launch([string]$lp) {
  Remove-Item -LiteralPath $lp -Force -ErrorAction SilentlyContinue
  $arg='--force-window=yes --geometry=1280x720 --pause --save-position-on-quit=no --start=3 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$lp+'" "'+$clip+'"'
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = (Join-Path $pkg 'mpv.exe')
  $psi.Arguments = $arg
  $psi.WorkingDirectory = $pkg
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  return [System.Diagnostics.Process]::Start($psi)
}
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 220 | Out-Null }
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 300 | Out-Null
  Start-Sleep -Milliseconds 150
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
function State([string]$name) { Msg ('script-message ui-state ' + (Join-Path $root ('_tmp\' + $name))) }

# ============ phase 1: read-only default ============
$p = Launch $log
Start-Sleep -Seconds 3
Shot 'p39-01-readonly-badge.png'
State 'p39-state-01.json'
Msg 'keypress ctrl+m'
Start-Sleep -Milliseconds 250
Msg 'keypress ctrl+0'
Start-Sleep -Milliseconds 250
Msg 'script-message click add'
Start-Sleep -Milliseconds 250
Msg 'script-message click add-prompt'
Start-Sleep -Milliseconds 250
Msg 'script-message click color-3'
Start-Sleep -Milliseconds 250
Msg 'script-message click delete-nearest'
Start-Sleep -Milliseconds 250
Msg 'script-message click edit-nearest'
Start-Sleep -Milliseconds 300
# seed markers through the debug hook (allowed in read-only)
Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 250
Msg 'script-message add three'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-goto 0500'
Start-Sleep -Milliseconds 250
Msg 'script-message add five'
Start-Sleep -Milliseconds 300
State 'p39-state-02.json'
Shot 'p39-02-readonly-with-markers.png'
# read-only double click on shield at 3s -> prompt, no edit
Msg 'script-message tl-hit-at 3,script-message tl-hit-at 3'
Start-Sleep -Milliseconds 600
Msg 'script-message tl-sel'
Shot 'p39-03-readonly-dblclick-prompt.png'
# badge click in read-only does nothing
Msg 'script-message badge-click'
Start-Sleep -Milliseconds 300

# ============ phase 2: F10 mode ============
Msg 'keypress f10'
Start-Sleep -Milliseconds 500
Shot 'p39-04-mode-badge.png'
State 'p39-state-03.json'
Msg 'script-message tl-sel'
Msg 'keypress ctrl+3'
Start-Sleep -Milliseconds 300
State 'p39-state-04.json'
# I / O / Shift+I / Shift+O / Ctrl+Shift+I / Ctrl+Shift+O
Msg 'keypress i'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-goto 0600'
Start-Sleep -Milliseconds 250
Msg 'keypress o'
Start-Sleep -Milliseconds 300
Msg 'keypress shift+i'
Start-Sleep -Milliseconds 300
Msg 'keypress shift+o'
Start-Sleep -Milliseconds 300
Msg 'keypress ctrl+shift+i'
Start-Sleep -Milliseconds 300
Msg 'keypress ctrl+shift+o'
Start-Sleep -Milliseconds 300
# select marker at 5s, Ctrl+Alt+M clear selected
Msg 'script-message tl-goto 0500'
Start-Sleep -Milliseconds 250
Msg 'script-message tl-hit-at 5'
Start-Sleep -Milliseconds 350
Msg 'keypress ctrl+alt+m'
Start-Sleep -Milliseconds 350
Msg 'script-message tl-sel'
# Shift+Enter removed: should not enter edit
Msg 'keypress shift+enter'
Start-Sleep -Milliseconds 250
Msg 'script-message tl-sel'
# enter edit state via m at existing marker (3s)
Msg 'script-message tl-goto 0300'
Start-Sleep -Milliseconds 250
Msg 'keypress m'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Shot 'p39-05-edit-badge.png'
Msg 'keypress .'
Start-Sleep -Milliseconds 300
Msg 'keypress esc'
Start-Sleep -Milliseconds 350
Msg 'script-message tl-sel'
# badge click in F10 -> toggle start_marker_mode on
Msg 'script-message badge-click'
Start-Sleep -Milliseconds 450
Shot 'p39-06-mode-badge-locked.png'
State 'p39-state-05.json'
Write-Output ('ui.json after lock: ' + (Get-Content -LiteralPath $ui -Raw))
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }

# ============ phase 3: restart with start_marker_mode=true ============
$log2=Join-Path $root '_tmp\p39-demo2.log'
$p2 = Launch $log2
Start-Sleep -Seconds 3
Shot 'p39-07-restart-in-mode-locked.png'
State 'p39-state-06.json'
Msg 'script-message badge-click'
Start-Sleep -Milliseconds 450
Shot 'p39-08-mode-unlocked-after-click.png'
Write-Output ('ui.json after unlock: ' + (Get-Content -LiteralPath $ui -Raw))
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p2.HasExited) { try { Stop-Process -Id $p2.Id -Force } catch {} }

Copy-Item $bk $ui -Force
if ($hadSc -and (Test-Path $scbk)) { Copy-Item -LiteralPath $scbk $sc -Force } elseif (-not $hadSc) { Remove-Item -LiteralPath $sc -Force -ErrorAction SilentlyContinue }
Write-Output 'p39 demo done'
