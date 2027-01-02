$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-p38-demo-before.json'
Copy-Item $ui $bk -Force
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 400
$pipe='sm-p38-demo'
$log=Join-Path $root '_tmp\p38-demo.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$p=Start-Process -FilePath (Join-Path $pkg 'mpv.exe') -ArgumentList $arg -WorkingDirectory $pkg -PassThru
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
Msg 'script-message add'
Start-Sleep -Milliseconds 500
Msg 'keypress m'
Start-Sleep -Milliseconds 700
Shot 'p38-edit-0-green.png'
Msg 'keypress 1'
Start-Sleep -Milliseconds 600
Shot 'p38-edit-1-red.png'
Msg 'keypress 3'
Start-Sleep -Milliseconds 600
Shot 'p38-edit-3-orange.png'
Msg 'keypress 6'
Start-Sleep -Milliseconds 600
Shot 'p38-edit-6-blue.png'
Msg 'keypress 7'
Start-Sleep -Milliseconds 600
Shot 'p38-edit-7-cyan.png'
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
if (Test-Path $log) { $t = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8); ($t -split "`n" | Select-String -Pattern 'Lua error|error' | Select-Object -First 5 | ForEach-Object { $_.Line }) }
Write-Output 'p38 demo done'