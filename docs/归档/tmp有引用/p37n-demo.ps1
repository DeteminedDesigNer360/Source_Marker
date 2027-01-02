$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-p37n.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$sc=Join-Path $root 'reference\标尺素材-30s-30fps.mp4.mpv-autosave.json'
$scbk=Join-Path $root '_tmp\sidecar-before-p37n.json'
$hadSc = Test-Path -LiteralPath $sc
if ($hadSc -and -not (Test-Path $scbk)) { Copy-Item -LiteralPath $sc $scbk -Force }
$pipe='sm-p37n'
$log=Join-Path $root '_tmp\p37n-demo.log'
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
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 250 | Out-Null }
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 300 | Out-Null
  Start-Sleep -Milliseconds 150
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
Msg 'script-message clear'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-goto 0100'
Start-Sleep -Milliseconds 300
Msg 'script-message add hello'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 0500'
Start-Sleep -Milliseconds 300
Msg 'script-message add'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 1000'
Start-Sleep -Milliseconds 300
Msg 'script-message add ten'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-goto 3'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-sel'
# A) 快速双击同一盾形 @10s（间隔≈0）→ 应进编辑态
Msg 'script-message tl-hit-at 10,script-message tl-hit-at 10'
Start-Sleep -Milliseconds 700
Msg 'script-message tl-sel'
Msg 'keypress ESC'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
# B) 慢双击：两击之间停 450 ms（>0.30）→ 应不进编辑（两次单击）
Msg 'script-message tl-hit-at 10'
Start-Sleep -Milliseconds 450
Msg 'script-message tl-hit-at 10'
Start-Sleep -Milliseconds 700
Msg 'script-message tl-sel'
# C) 第二击横移 3 px（>2）→ 应不进编辑
Msg 'script-message tl-hit-at 10 0,script-message tl-hit-at 10 3'
Start-Sleep -Milliseconds 700
Msg 'script-message tl-sel'
# D) 概览条快速双击（同一点）→ 应回整片
Msg 'script-message tl-set 5 10'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-hit 800 798,script-message tl-hit 800 798'
Start-Sleep -Milliseconds 700
Msg 'script-message tl-sel'
Shot 'p37n-1-after-overview-dbl.png'
# E) 概览条慢双击（间隔 450 ms）→ 不应回整片
Msg 'script-message tl-set 5 10'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-hit 800 798'
Start-Sleep -Milliseconds 450
Msg 'script-message tl-hit 800 798'
Start-Sleep -Milliseconds 600
Msg 'script-message tl-sel'

Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
if ($hadSc -and (Test-Path $scbk)) { Copy-Item -LiteralPath $scbk $sc -Force } elseif (-not $hadSc) { Remove-Item -LiteralPath $sc -Force -ErrorAction SilentlyContinue }
if (Test-Path $log) { $t = [System.IO.File]::ReadAllText($log, [System.Text.Encoding]::UTF8); ($t -split ([char]10) | Select-String -Pattern 'Lua error|attempt to' | Select-Object -First 5 | ForEach-Object { $_.Line }) }
Write-Output 'p37k demo done'
