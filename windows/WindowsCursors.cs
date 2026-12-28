using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;
using System.Windows.Interop;
using System.Windows.Input;

namespace AnimatedPointer {
    sealed class CursorHandle : SafeHandleZeroOrMinusOneIsInvalid {
        public CursorHandle(IntPtr h):base(true) {SetHandle(h);}
        protected override bool ReleaseHandle(){return Native.DestroyCursor(handle);}
    }
    static class Native {
        [StructLayout(LayoutKind.Sequential)]internal struct IconInfo {public int icon; public uint x,y;public IntPtr mask,color;}
        [StructLayout(LayoutKind.Sequential)]internal struct BitmapInfo {public int type,width,height,stride;public ushort planes,bpp;public IntPtr data;}
        [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr LoadImage(IntPtr module,string name,uint type,int width,int height,uint flags);
        [DllImport("user32.dll",SetLastError=true)]internal static extern bool DestroyCursor(IntPtr cursor);
        [DllImport("user32.dll",SetLastError=true)]static extern bool GetIconInfo(IntPtr cursor,out IconInfo info);
        [DllImport("gdi32.dll",SetLastError=true)]static extern int GetObjectW(IntPtr obj,int bytes,out BitmapInfo result);
        [DllImport("gdi32.dll")]static extern bool DeleteObject(IntPtr obj);
        [DllImport("user32.dll",SetLastError=true)]internal static extern bool DrawIconEx(IntPtr dc,int x,int y,IntPtr cursor,int w,int h,uint index,IntPtr brush,uint flags);
        [DllImport("user32.dll",SetLastError=true)]static extern bool SetSystemCursor(IntPtr cur,uint id);
        [DllImport("user32.dll",SetLastError=true,CharSet=CharSet.Unicode)]static extern bool SystemParametersInfo(uint action,uint param,IntPtr data,uint flags);
        [DllImport("user32.dll")]static extern uint GetDpiForSystem();
        [DllImport("user32.dll")]static extern IntPtr LoadCursorW(IntPtr module,IntPtr id);
        internal static readonly Dictionary<string,uint> Ids=new Dictionary<string,uint>{
            {"Arrow",32512},{"IBeam",32513},{"Hand",32649},{"UpArrow",32516},{"No",32648},{"Help",32651},
            {"AppStarting",32650},{"Crosshair",32515},{"NWPen",32631},{"Wait",32514},{"SizeNWSE",32642},{"SizeAll",32646},
            {"SizeNS",32645},{"SizeWE",32644},{"SizeNESW",32643}};
        internal static uint Dpi {get {try {uint d=GetDpiForSystem();return d<72?96:d;}catch(EntryPointNotFoundException){return 96;}}}
        internal static int Side(int size){return Math.Max(32,Math.Min(256,(int)Math.Round(size*Dpi/96.0,MidpointRounding.AwayFromZero)));}
        internal static IntPtr Shared(string name){return LoadCursorW(IntPtr.Zero,new IntPtr(Ids[name]));}
        internal static CursorHandle Open(NativeFile file){
            string path=Path.Combine(Path.GetTempPath(),"pointer-"+Guid.NewGuid().ToString("N")+".ani");
            try{
                using(var fs=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None))fs.Write(file.Data,0,file.Data.Length);
                IntPtr h=LoadImage(IntPtr.Zero,path,2,file.Side,file.Side,0x10); // LR_LOADFROMFILE, deliberately no LR_DEFAULTSIZE
                if(h==IntPtr.Zero)throw new Win32Exception(Marshal.GetLastWin32Error(),"Windows 无法加载 "+file.Slot.name+" 的动态指针。");return new CursorHandle(h);
            }finally{try{File.Delete(path);}catch(IOException){}catch(UnauthorizedAccessException){}}
        }
        internal static void Verify(NativeFile file,CursorHandle h){
            IconInfo m;if(!GetIconInfo(h.DangerousGetHandle(),out m))throw new Win32Exception(Marshal.GetLastWin32Error());
            try{
                BitmapInfo b;
                if(m.icon!=0||m.x!=file.X||m.y!=file.Y||m.color==IntPtr.Zero||GetObjectW(m.color,Marshal.SizeOf(typeof(BitmapInfo)),out b)==0||b.width!=file.Side||b.height!=file.Side)
                    throw new InvalidDataException(file.Slot.name+" 的指针尺寸或点击位置与方案不一致。请尝试较小尺寸。");
            }finally{if(m.mask!=IntPtr.Zero)DeleteObject(m.mask);if(m.color!=IntPtr.Zero)DeleteObject(m.color);GC.KeepAlive(h);}
        }
        internal static Cursor Preview(NativeFile file){var h=Open(file);try{Verify(file,h);return CursorInteropHelper.Create(h);}catch{h.Dispose();throw;}}
        internal static void Apply(string slot,CursorHandle h){
            if(!SetSystemCursor(h.DangerousGetHandle(),Ids[slot]))throw new Win32Exception(Marshal.GetLastWin32Error(),"Windows 未接受指针 "+slot+"。");
            // Windows takes ownership of the newly loaded, non-shared handle.
            h.SetHandleAsInvalid();
        }
        internal static void Restore(){
            // SPI_SETCURSORS reloads the user's existing settings, with no registry writes.
            if(!SystemParametersInfo(0x0057,0,IntPtr.Zero,0))throw new Win32Exception(Marshal.GetLastWin32Error(),"Windows 未能重新载入原指针，请再点一次恢复。");
        }
    }
    interface IDesktop {
        void Assign(string slot,CursorHandle cursor);
        void Reload();
        IDisposable BeginRecovery();
    }
    sealed class WindowsDesktop:IDesktop {
        public void Assign(string slot,CursorHandle cursor){Native.Apply(slot,cursor);}
        public void Reload(){Native.Restore();}
        public IDisposable BeginRecovery(){return new Recovery();}
    }
    // A helper lives only for the duration of a user-approved desktop session. It has no startup entry.
    sealed class Recovery:IDisposable {
        readonly EventWaitHandle done;
        internal Recovery(){
            string key=Guid.NewGuid().ToString("N"),name="Local\\BearLulu-"+key;
            done=new EventWaitHandle(false,EventResetMode.ManualReset,name+"-done");
            try{
                using(var ready=new EventWaitHandle(false,EventResetMode.ManualReset,name+"-ready"))using(var parent=Process.GetCurrentProcess()){
                    var info=new ProcessStartInfo(parent.MainModule.FileName,"--recovery "+parent.Id+" "+key){UseShellExecute=false,CreateNoWindow=true,WindowStyle=ProcessWindowStyle.Hidden};
                    using(var child=Process.Start(info)){
                        if(!ready.WaitOne(5000)||child.HasExited)throw new InvalidOperationException("无法启动异常退出恢复保护，已取消应用。");
                    }
                }
            }catch{Dispose();throw;}
        }
        public void Dispose(){done.Set();done.Dispose();}
        public static int Watch(string[] args,Action recover){
            int pid;Guid key;
            if(args.Length!=3||!int.TryParse(args[1],out pid)||!Guid.TryParseExact(args[2],"N",out key))return 2;
            string name="Local\\BearLulu-"+key.ToString("N");
            try{
                using(var done=EventWaitHandle.OpenExisting(name+"-done"))using(var ready=EventWaitHandle.OpenExisting(name+"-ready"))using(var parent=Process.GetProcessById(pid))using(var self=Process.GetCurrentProcess()){
                    if(parent.SessionId!=self.SessionId||!string.Equals(parent.MainModule.FileName,self.MainModule.FileName,StringComparison.OrdinalIgnoreCase))return 3;
                    ready.Set();while(!done.WaitOne(200)){
                        if(parent.HasExited){if(!done.WaitOne(0))recover();break;}
                    }
                }
                return 0;
            }catch(Exception){return 1;}
        }
    }
    sealed class Prepared:IDisposable {
        internal readonly List<KeyValuePair<string,CursorHandle>> Handles=new List<KeyValuePair<string,CursorHandle>>();
        public static Prepared Build(Family f,Profile p,Render render,int side){
            if(p.Count==0)throw new InvalidOperationException("没有要替换的状态，请先选择动图。");
            var result=new Prepared();
            try {
                for(int i=0;i<f.steps.Length;i++){
                    if(p.picks[i]=="-")continue;
                    var cur=render.Compile(f,p,i,side);var h=Native.Open(cur);
                    result.Handles.Add(new KeyValuePair<string,CursorHandle>(cur.Slot.win,h));Native.Verify(cur,h);
                }
                return result;
            }catch{result.Dispose();throw;}
        }
        public void Dispose(){foreach(var slot in Handles)slot.Value.Dispose();Handles.Clear();}
    }
    sealed class DesktopSession:IDisposable {
        readonly IDesktop desktop; readonly object gate=new object(); IDisposable recovery;Timer timeout;long epoch;
        bool active;bool closing;
        public bool Active {get {lock(gate)return active;}}
        public event Action<Exception> Expired;
        public DesktopSession(IDesktop desktop){this.desktop=desktop;}
        public void Begin(Prepared next,int durationMilliseconds){
            lock(gate){
                if(closing)throw new ObjectDisposedException("session");
                if(next.Handles.Count==0)throw new InvalidOperationException("没有选择指针。");
                if(active)EndLocked();
                recovery=desktop.BeginRecovery();active=true;long current=++epoch;
                try{
                    foreach(var h in next.Handles)desktop.Assign(h.Key,h.Value);
                    if(durationMilliseconds>0)timeout=new Timer(ignored=>OnTimeout(current),null,durationMilliseconds,Timeout.Infinite);
                }catch{EndLocked();throw;}
            }
        }
        void OnTimeout(long ticket){
            Exception error=null;
            lock(gate){if(!active||ticket!=epoch)return;try{EndLocked();}catch(Exception ex){error=ex;}}
            var notify=Expired;if(notify!=null)notify(error);
        }
        void EndLocked(){
            ++epoch;if(timeout!=null){timeout.Dispose();timeout=null;}
            if(!active)return;desktop.Reload();active=false;
            if(recovery!=null){recovery.Dispose();recovery=null;}
        }
        public void Stop(){lock(gate)EndLocked();}
        public void Dispose(){lock(gate){closing=true;EndLocked();}}
    }
}
