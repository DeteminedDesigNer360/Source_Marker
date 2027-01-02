$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-p36c-before.json'
Copy-Item $ui $bk -Force
Get-Process -Name mpv -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -notmatch '30min' } | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 400
$pipe='sm-p36c'
$log=Join-Path $root '_tmp\p36c.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --start=10 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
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
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-tc-tune 0 0'
Start-Sleep -Milliseconds 500
Shot 'p36c-tune-0-0.png'
Msg 'script-message tl-tc-tune -6 5'
Start-Sleep -Milliseconds 500
Shot 'p36c-tune-m6-p5.png'
Msg 'quit'
Start-Sleep -Milliseconds 900
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
Write-Output 'p36c done'