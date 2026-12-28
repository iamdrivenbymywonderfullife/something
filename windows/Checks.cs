#if CHECK
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using System.Reflection;

namespace AnimatedPointer {
    // Test backend never calls SetSystemCursor or SPI_SETCURSORS.
    sealed class MemoryDesktop:IDesktop,IDisposable {
        internal int writes,reloads,fault=-1;public bool watched;
        public void Assign(string slot,CursorHandle h){if(h.IsInvalid||h.IsClosed)throw new InvalidDataException();if(writes==fault)throw new ArgumentException("test failure");writes++;}
        public void Reload(){reloads++;}
        public IDisposable BeginRecovery(){watched=true;return this;}
        public void Dispose(){watched=false;}
    }
    static partial class Checks {
        static string root; static int files;
        static void Must(bool ok,string msg){if(!ok)throw new InvalidDataException(msg);}
        static void TestNative(NativeFile f,bool draw){
            using(var h=Native.Open(f)){
                Native.Verify(f,h);
                if(draw){
                    var seen=new HashSet<int>();
                    using(var bmp=new Bitmap(f.Side,f.Side))using(var g=Graphics.FromImage(bmp)){
                        for(int i=0;i<f.Count;i++){
                            g.Clear(Color.FromArgb(248,247,240));IntPtr dc=g.GetHdc();try{
                                Must(Native.DrawIconEx(dc,0,0,h.DangerousGetHandle(),f.Side,f.Side,(uint)i,IntPtr.Zero,3),f.Name+" cannot render frame "+i);
                            }finally{g.ReleaseHdc(dc);}
                            int hash=11;for(int y=0;y<f.Side;y+=3)for(int x=0;x<f.Side;x+=3)hash=unchecked(hash*31+bmp.GetPixel(x,y).ToArgb());seen.Add(hash);
                            if(i==0)bmp.Save(Path.Combine(root,"frame-"+f.Name+".png"),System.Drawing.Imaging.ImageFormat.Png);
                        }
                    }
                    Must(seen.Count>1,f.Name+" not animated");
                }
            }
            files++;
        }
        static void TestSession(Family family,Profile p,Render render){
            using(var guard=new Recovery()){Console.WriteLine("Recovery handshake OK");}
            var fake=new MemoryDesktop();
            using(var s=new DesktopSession(fake))using(var ev=new ManualResetEvent(false)){
                s.Expired+=e=>ev.Set();
                using(var all=Prepared.Build(family,p,render,95)){
                    s.Begin(all,100);Must(s.Active&&fake.watched&&fake.writes==15,"apply");Must(ev.WaitOne(2000)&&!s.Active&&fake.reloads==1&&!fake.watched,"timeout");
                    fake.fault=fake.writes+3;try{s.Begin(all,0);throw new Exception("expected failure");}catch(ArgumentException){}Must(!s.Active&&fake.reloads==2&&!fake.watched,"rollback");
                    fake.fault=-1;s.Begin(all,0);s.Stop();Must(fake.reloads==3&&!s.Active,"restore");
                    s.Begin(all,100);s.Begin(all,0);Thread.Sleep(200);Must(s.Active,"stale timer");s.Stop();
                }
            }
            Must(!fake.watched&&fake.reloads==5,"guard");
        }
        static void Core(Catalog catalog,Render render,string[] args){
            Console.WriteLine("DPI {0} / nominal 95 -> device {1}",Native.Dpi,Native.Side(95));int decoded=0,frames=0;
            foreach(var f in catalog.Groups.Values){
                foreach(var a in f.items){
                    var art=render.Display(a.id,null,null,64,false);Must(art.Frames.Length==a.n&&art.Ends.Last()==a.ms,a.id);decoded++;frames+=a.n;
                }
                Console.WriteLine("Decoded {0} {1} clips",f.role,f.items.Length);
                foreach(string style in f.role=="lulu"?new[]{"orange","candy"}:new[]{"bear"}){
                    var p=f.Initial();p.style=style;Family g;
                    Must(Native.Ids[f.steps[10].win]==32642&&Native.Ids[f.steps[11].win]==32646&&
                        Native.Ids[f.steps[12].win]==32645&&Native.Ids[f.steps[13].win]==32644&&
                        Native.Ids[f.steps[14].win]==32643,"direction ids");
                    var custom=p.Copy();custom.size=113;custom.picks[3]="-";custom.picks[1]=custom.picks[6];
                    var legacy=custom.Copy();legacy.picks=legacy.picks.Take(12).ToArray();
                    Must(f.Clean(legacy).Fingerprint==custom.Fingerprint,"legacy settings");
                    Must(catalog.Import(legacy.Link(f),out g).Fingerprint==custom.Fingerprint,"legacy link");
                    var legacyRows=custom.Text(f).Split('\n');
                    var oldText=string.Join("\n",legacyRows.Take(13).Concat(legacyRows.Skip(16).Take(2)));
                    Must(catalog.Import(oldText,out g).Fingerprint==custom.Fingerprint,"legacy text");
                    foreach(int n in new[]{11,13,14}){
                        try{catalog.Import(string.Join("\n",legacyRows.Take(n+1)),out g);throw new Exception("partial");}catch(FormatException){}
                    }
                    custom.picks[12]="-";custom.picks[14]=p.picks[0];
                    Must(catalog.Import(custom.Link(f),out g).Fingerprint==custom.Fingerprint,"custom resize link");
                    using(var prepared=Prepared.Build(f,custom,render,95)){
                        Must(prepared.Handles.Count==13&&!prepared.Handles.Any(key=>key.Key=="SizeNS"),"resize skip");
                    }
                    Must(catalog.Import(p.Link(f),out g).Fingerprint==p.Fingerprint&&g==f,"web scheme");
                    var text=p.Text(f);Must(catalog.Import(text.Substring(0,text.IndexOf("https://",StringComparison.Ordinal)),out g).Fingerprint==p.Fingerprint,"text scheme");
                    foreach(int nominal in new[]{95,32,48,64,80,96,128}){
                        p.size=nominal;for(int i=0;i<f.steps.Length;i++){
                            Must(Native.Shared(f.steps[i].win)!=IntPtr.Zero,"missing system state");
                            var item=render.Compile(f,p,i,Native.Side(p.size));
                            TestNative(item,nominal==95);
                            if(nominal==95)using(Cursor c=Native.Preview(item)){Must(c!=null,"no local cursor");}
                        }
                    }
                    p.size=95;
                    if(args.Contains("packs"))Exporter.Save(Path.Combine(root,style+"-95.zip"),f,p,Native.Side(95),render);
                    Console.WriteLine("Checked {0} / {1} compiled pointers",style,files);
                }
            }
            var bear=catalog.Groups["bear"];var prof=bear.Initial();prof.picks[2]="-";prof.picks[4]="B009";
            Family imported;Must(catalog.Import(prof.Link(bear),out imported).Fingerprint==prof.Fingerprint,"custom imported");
            try{catalog.Import(prof.Link(bear).Replace("B011","L092"),out imported);throw new Exception("mixed");}catch(FormatException){}
            TestSession(bear,bear.Initial(),render);
            Must(decoded==201&&frames==4054&&files==315,"wrong total");Console.WriteLine("OK - 201 clips / 4054 frames / 315 native cursor loads / recovery and imports");
        }
        static partial void Views(Catalog c,Render r,string[] args);
        [STAThread] public static int Main(string[] args){
            if(args.Length>0&&args[0]=="--recovery")return Recovery.Watch(args,()=>{throw new InvalidOperationException("unexpected restore in test");});
            root=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"test");Directory.CreateDirectory(root);
            try{
                using(var c=new Catalog()){var r=new Render(c);if(!args.Contains("views"))Core(c,r,args);Views(c,r,args);}return 0;
            }catch(Exception e){Console.WriteLine(e);return 1;}
        }
    }
}
#endif
