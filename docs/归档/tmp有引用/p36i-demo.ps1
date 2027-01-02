$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-p36-inputhide.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$pipe='sm-p36i-demo'
$log=Join-Path $root '_tmp\p36i-demo.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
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
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 400 | Out-Null
  Start-Sleep -Milliseconds 250
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
$tag = $args[0]
Msg 'script-message add'
Start-Sleep -Milliseconds 500
Msg 'keypress m'
Start-Sleep -Milliseconds 700
Shot ('p36i-' + $tag + '-1-edit.png')
Msg 'keypress t'
Start-Sleep -Milliseconds 900
Shot ('p36i-' + $tag + '-2-typing.png')
Msg 'keypress ESC'
Start-Sleep -Milliseconds 700
Shot ('p36i-' + $tag + '-3-after-esc.png')
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
if (Test-Path $log) { $t = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8); ($t -split "`n" | Select-String -Pattern 'Lua error|input' | Select-Object -First 8 | ForEach-Object { $_.Line }) }
Write-Output ('p36i demo done ' + $tag)