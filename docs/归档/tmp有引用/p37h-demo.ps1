$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-p37hover.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$sc=Join-Path $root 'reference\标尺素材-30s-30fps.mp4.mpv-autosave.json'
$scbk=Join-Path $root '_tmp\sidecar-before-p37hover.json'
$hadSc = Test-Path -LiteralPath $sc
if ($hadSc -and -not (Test-Path $scbk)) { Copy-Item -LiteralPath $sc $scbk -Force }
$pipe='sm-p37h'
$log=Join-Path $root '_tmp\p37h-demo.log'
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
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 300 | Out-Null }
function TypeStr([string]$s) {
  $list = @()
  for ($i = 0; $i -lt 12; $i++) { $list += 'keypress bs' }
  foreach ($ch in $s.ToCharArray()) { $list += ('keypress ' + $ch) }
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ($list -join ',') -WaitMs 400 | Out-Null
}
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 400 | Out-Null
  Start-Sleep -Milliseconds 200
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
Msg 'script-message clear'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 0100'
Start-Sleep -Milliseconds 500
Msg 'script-message add hello'
Start-Sleep -Milliseconds 600
Msg 'script-message tl-goto 0500'
Start-Sleep -Milliseconds 500
Msg 'script-message add'
Start-Sleep -Milliseconds 600
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 500
Shot 'p37h-0-timeline.png'
Msg 'script-message tl-hover-at 1'
Start-Sleep -Milliseconds 120
Shot 'p37h-1-hover-early-nodelay.png'
Start-Sleep -Milliseconds 800
Shot 'p37h-2-hover-with-comment.png'
Msg 'script-message tl-hover-at 5'
Start-Sleep -Milliseconds 900
Shot 'p37h-3-hover-empty-comment.png'
Msg 'script-message tl-hover 182 780'
Start-Sleep -Milliseconds 300
Shot 'p37h-3b-below-shield.png'
Msg 'script-message tl-hover 0 0'
Start-Sleep -Milliseconds 300
Shot 'p37h-4-after-leave.png'
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
if ($hadSc -and (Test-Path $scbk)) { Copy-Item -LiteralPath $scbk $sc -Force } elseif (-not $hadSc) { Remove-Item -LiteralPath $sc -Force -ErrorAction SilentlyContinue }
if (Test-Path $log) { $t = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8); ($t -split ([char]10) | Select-String -Pattern 'Lua error|attempt to' | Select-Object -First 5 | ForEach-Object { $_.Line }) }
Write-Output 'p37h demo done'
