#if CHECK
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
namespace AnimatedPointer {
    sealed partial class Home {
        internal void Compact(bool small){Adapt(small);}
        internal void BuildTest(string role,string style,int k,int size,string background){
            prefs.current=role;P.style=style;P.size=size;Index=k;SetBackground(background);UpdateView();
        }
        internal bool LoadedForTest{get{return ready;}}
        internal Gallery TestGallery(){return new Gallery(null,F,Index,P.picks[Index],render);}
        internal void TestChanges(){
            string old=P.picks[Index];Pick("-");if(P.picks[Index]!="-")throw new Exception("keep");Undo();if(P.picks[Index]!=old)throw new Exception("undo");
            if(F.role=="lulu"){StyleChange("candy");FamilyChange("bear");FamilyChange("lulu");if(P.style!="candy"||P.size!=95)throw new Exception("cross family");}
        }
    }
    static partial class Checks {
        static void Pump(int ms){var frame=new DispatcherFrame();var t=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(ms)};t.Tick+=(s,e)=>{t.Stop();frame.Continue=false;};t.Start();Dispatcher.PushFrame(frame);}
        static void Board(Window window,int width,int height,string name){
            var element=(FrameworkElement)window.Content;
            element.Measure(new Size(width,height));element.Arrange(new Rect(0,0,width,height));element.UpdateLayout();
            var shot=new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32);shot.Render(element);
            var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(shot));using(var f=File.Create(Path.Combine(root,name+".png")))png.Save(f);
        }
        static partial void Views(Catalog c,Render r,string[] args){
            var app=Program.Bootstrap();Console.WriteLine("WPF started");
            var desktop=new MemoryDesktop();
            using(var home=new Home(c,desktop,true)){
                Console.WriteLine("WPF window resources and controls loaded");
                foreach(var flavor in new[]{"bear","orange","candy"}){
                    var t=Stopwatch.StartNew();home.BuildTest(flavor=="bear"?"bear":"lulu",flavor,flavor=="candy"?14:flavor=="orange"?12:13,95,flavor=="candy"?"Dark":"Light");
                    while(!home.LoadedForTest&&t.ElapsedMilliseconds<10000)Pump(50);
                    Console.WriteLine("Preview "+flavor+" in "+t.ElapsedMilliseconds+" ms");Must(home.LoadedForTest,"Missing stage: "+home.Label("Message").Text);
                    Must(home.Label("Count").Text=="已选 15 / 15 项","slot total");
                    Pump(550);home.Compact(false);Board(home.Win,1128,721,"ui-"+flavor);home.Compact(true);Board(home.Win,892,532,"compact-"+flavor);
                }
                home.TestChanges();
                using(var gallery=home.TestGallery()){
                    Pump(1400);Board(gallery.Win,902,656,"dialog-gallery");gallery.Get<TextBox>("Search").Text="L092";Pump(650);
                    Must(gallery.Label("Counter").Text=="1 / 1 页","search");Board(gallery.Win,806,541,"dialog-search");
                }
                var prompt=new Prompt(null,"导入方案","从网页复制分享链接，或粘贴清单。","导入预览",true);Board(prompt.Win,506,177,"dialog-prompt");
            }
            Pump(700);Must(!desktop.watched&&desktop.writes==0&&desktop.reloads==0,"live access");Console.WriteLine("Layout, stage, gallery, undo and separate choices OK; zero system changes");app.Shutdown();
        }
    }
}
#endif
