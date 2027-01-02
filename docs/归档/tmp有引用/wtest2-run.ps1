$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r59\mpv-player'
$pipe='sm-wt2'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 300
$arg='--force-window=yes --geometry=1600x900 --pause --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --script="'+$root+'\_tmp\wtest2.lua" "'+$clip+'"'
$p=Start-Process -FilePath (Join-Path $pkg 'mpv.exe') -ArgumentList $arg -WorkingDirectory $pkg -PassThru
Start-Sleep -Seconds 3
$msg=Join-Path $root 'tools\mpv-msg.ps1'
$o=Join-Path $root '_tmp\wtest2.png'
Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
& powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 400 | Out-Null
Start-Sleep -Milliseconds 300
& powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages 'quit' -WaitMs 200 | Out-Null
Start-Sleep -Milliseconds 700
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Write-Output ('zt shot ' + (Test-Path $o))