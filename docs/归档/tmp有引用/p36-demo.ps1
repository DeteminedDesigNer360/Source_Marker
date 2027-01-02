$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-p36-demo-before.json'
Copy-Item $ui $bk -Force
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 400
$pipe='sm-p36-demo'
$log=Join-Path $root '_tmp\p36-demo.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$p=Start-Process -FilePath (Join-Path $pkg 'mpv.exe') -ArgumentList $arg -WorkingDirectory $pkg -PassThru
Start-Sleep -Seconds 3
$msg=Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 300 | Out-Null }
# mpv 的退格键名是 bs（不是 BACKSPACE——上一版写成 BACKSPACE，mpv 直接报 'not a valid input name'，文本没清掉）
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
Msg 'script-message tl-goto 1000'
Start-Sleep -Milliseconds 500
Shot 'p36-0-initial.png'
# 1) 点中点（播放头时间戳）→ 输入 10s0f → goto
Msg 'script-message tl-hit 800 742'
Start-Sleep -Milliseconds 600
TypeStr '1000'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36-1-after-goto.png'
# 2) 点左端（起点）→ 输入 20s0f → 范围 [20,30]，播放头 10 在范围外 → 应移入并内缩
Msg 'script-message tl-hit 180 742'
Start-Sleep -Milliseconds 600
TypeStr '2000'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36-2-start20.png'
# 3) 回到整片后用右端设终点 5s → 范围 [0,5]，播放头 > 5 → 应移到 5s 内缩一点
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-goto 1000'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-hit 1410 742'
Start-Sleep -Milliseconds 600
TypeStr '500'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36-3-end5.png'
# 4) 右端再设终点 30s → 整片
Msg 'script-message tl-hit 1410 742'
Start-Sleep -Milliseconds 600
TypeStr '3000'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36-4-full.png'
# 5) 左端设 29s → 夹到 t1−minspan=28.667（钉住另一端），播放头移入
Msg 'script-message tl-hit 180 742'
Start-Sleep -Milliseconds 600
TypeStr '2900'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 800
Shot 'p36-5-clamp.png'
Msg 'quit'
Start-Sleep -Milliseconds 900
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Copy-Item $bk $ui -Force
Write-Output 'p36 demo done'