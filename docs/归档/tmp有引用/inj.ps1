
param([int]$Pid_=15604,[string]$Action='zoom',[int]$N=5,[int]$X=694,[int]$Y=694,[int]$Delta=120,[string]$Out='')
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public class Inj {
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] p, int cb);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a,uint b,bool at);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int cx,int cy,uint flags);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
  public struct RECT { public int L,T,R,B; }
  public delegate bool EnumProc(IntPtr h,IntPtr l);
  public static void Key(ushort vk,bool up){ INPUT[] a=new INPUT[1]; a[0].type=1; a[0].u.ki.wVk=vk; a[0].u.ki.dwFlags=up?2u:0u; SendInput(1,a,Marshal.SizeOf(typeof(INPUT))); }
  public static void Tap(ushort vk){ Key(vk,false); System.Threading.Thread.Sleep(40); Key(vk,true); }
  public static void Wheel(int delta){ INPUT[] a=new INPUT[1]; a[0].type=0; a[0].u.mi.dwFlags=0x0800u; a[0].u.mi.mouseData=unchecked((uint)delta); SendInput(1,a,Marshal.SizeOf(typeof(INPUT))); }
  public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(120); INPUT[] d=new INPUT[1]; d[0].type=0; d[0].u.mi.dwFlags=0x0002u; SendInput(1,d,Marshal.SizeOf(typeof(INPUT))); INPUT[] u=new INPUT[1]; u[0].type=0; u[0].u.mi.dwFlags=0x0004u; SendInput(1,u,Marshal.SizeOf(typeof(INPUT))); }
  public static IntPtr MainWindow(int pid){ IntPtr best=IntPtr.Zero; int ba=0; EnumProc cb=(h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p!=(uint)pid) return true; if(!IsWindowVisible(h)) return true; RECT r; GetWindowRect(h,out r); int a=(r.R-r.L)*(r.B-r.T); if(a>ba){ba=a;best=h;} return true; }; EnumWindows(cb,IntPtr.Zero); return best; }
  public static bool Raise(IntPtr h){
    if(IsIconic(h)){ SendMessage(h,0x0112,(IntPtr)0xF120,IntPtr.Zero); System.Threading.Thread.Sleep(800); }
    for(int i=0;i<5;i++){
      uint pid; uint ft=GetWindowThreadProcessId(GetForegroundWindow(),out pid);
      uint mt=GetCurrentThreadId();
      AttachThreadInput(mt,ft,true);
      SetWindowPos(h,(IntPtr)(-1),0,0,0,0,0x0003); SetWindowPos(h,(IntPtr)(-2),0,0,0,0,0x0003);
      BringWindowToTop(h); SetForegroundWindow(h);
      AttachThreadInput(mt,ft,false);
      System.Threading.Thread.Sleep(250);
      if(GetForegroundWindow()==h) return true;
    }
    return GetForegroundWindow()==h;
  }
}
'@
$h = [Inj]::MainWindow($Pid_)
if ($h -eq [IntPtr]::Zero) { "hwnd=NOTFOUND"; exit 1 }
"hwnd=$h"
$ok = [Inj]::Raise($h)
"raise=$ok fg=" + ([Inj]::GetForegroundWindow())
if (-not $ok) { exit 2 }
Start-Sleep -Milliseconds 400
if ($Action -eq 'shot') {
  Add-Type -AssemblyName System.Drawing
  $bmp = New-Object System.Drawing.Bitmap 1280,800
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen(0,0,0,0,(New-Object System.Drawing.Size 1280,800))
  $g.Dispose()
  $bmp.Save($Out,[System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  "shot saved"
}
elseif ($Action -eq 'zoom') { for($i=0;$i -lt $N;$i++){ [Inj]::Tap(0xBB); Start-Sleep -Milliseconds 260 } ; "tapped $N x '='" }
elseif ($Action -eq 'zoomout') { for($i=0;$i -lt $N;$i++){ [Inj]::Tap(0xBD); Start-Sleep -Milliseconds 260 } ; "tapped $N x '-'" }
elseif ($Action -eq 'wheel') { [void][Inj]::SetCursorPos($X,$Y); Start-Sleep -Milliseconds 300; for($i=0;$i -lt $N;$i++){ [Inj]::Wheel($Delta); Start-Sleep -Milliseconds 1000 } ; "wheeled $N delta=$Delta" }
elseif ($Action -eq 'click') { [Inj]::Click($X,$Y); "clicked $X,$Y" }
"fg_end=" + ([Inj]::GetForegroundWindow())