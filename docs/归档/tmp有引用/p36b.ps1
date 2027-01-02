$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-p36b-before.json'
Copy-Item $ui $bk -Force
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 400
$pipe='sm-p36b'
$log=Join-Path $root '_tmp\p36b.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$p=Start-Process -FilePath (Join-Path $pkg 'mpv.exe') -ArgumentList $arg -WorkingDirectory $pkg -PassThru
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
  Start-Sleep -Milliseconds 250
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-goto 100'
Start-Sleep -Milliseconds 500
Shot 'p36b-0-before.png'
Msg 'script-message tl-hit 800 742'
Start-Sleep -Milliseconds 600
TypeStr '500'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36b-1-goto5.png'
# invalid input
Msg 'script-message tl-hit 800 742'
Start-Sleep -Milliseconds 600
TypeStr 'zzz'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36b-2-bad.png'
Msg 'quit'
Start-Sleep -Milliseconds 900
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
Write-Output 'p36b done'