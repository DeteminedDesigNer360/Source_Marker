$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-vtest.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$pipe='sm-vtest'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --script="'+$root+'\_tmp\vtest.lua" "'+$clip+'"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe')
$psi.Arguments = $arg
$psi.WorkingDirectory = $pkg
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 3
$msg=Join-Path $root 'tools\mpv-msg.ps1'
$o=Join-Path $root '_tmp\vtest.png'
Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
& powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 400 | Out-Null
Start-Sleep -Milliseconds 300
& powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages 'quit' -WaitMs 200 | Out-Null
Start-Sleep -Milliseconds 700
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
Write-Output ('vtest shot ' + (Test-Path -LiteralPath $o))