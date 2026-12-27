using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace AnimatedPointer {
    abstract class View {
        internal readonly Window Win;
        internal T Get<T>(string label)where T:class{return (T)Win.FindName(label);}
        internal TextBlock Label(string label){return Get<TextBlock>(label);}
        internal Button Btn(string label){return Get<Button>(label);}
        internal Image Pic(string label){return Get<Image>(label);}
        internal void Show(string label,bool v){Get<UIElement>(label).Visibility=v?Visibility.Visible:Visibility.Collapsed;}
        internal void Toggle(string label,bool on){Btn(label).Tag=on?"on":"off";}
        internal void Click(string label,Action fn){Btn(label).Click+=(s,e)=>fn();}
        internal static object Load(string file){using(var s=Assembly.GetExecutingAssembly().GetManifestResourceStream(file))return XamlReader.Load(s);}
        internal static Brush BrushOf(string hex){var b=new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));b.Freeze();return b;}
        internal static void Theme(string name){
            bool bear=name=="bear",candy=name=="candy";
            string[] keys={"Accent","Tint","AccentLine","Canvas","Text","Muted","Line"};
            var colors=bear?new[]{"#125C4B","#E1F3EB","#6EA695","#F4F6F3","#213831","#5D6E68","#DAE4DE"}:
                candy?new[]{"#9E3455","#FBE6EC","#D781A0","#FAF5F6","#422B33","#765861","#EBDDE3"}:
                new[]{"#94450E","#FFF0D8","#D89C62","#FBF7F0","#422E20","#765F4B","#EAE0D2"};
            for(int i=0;i<keys.Length;i++)Application.Current.Resources[keys[i]]=BrushOf(colors[i]);
        }
        protected View(string file,Window owner){
            Win=(Window)Load(file);if(owner!=null){Win.Owner=owner;Win.Icon=owner.Icon;}
            var screen=SystemParameters.WorkArea;
            if(!double.IsNaN(Win.Height)){Win.Height=Math.Max(Win.MinHeight,Math.Min(Win.Height,screen.Height-18));Win.Width=Math.Max(Win.MinWidth,Math.Min(Win.Width,screen.Width-14));}
        }
        internal static Button Tile(string name){
            var b=new Button{Style=(Style)Application.Current.FindResource("Tile")};AutomationProperties.SetName(b,name);return b;
        }
        internal static TextBlock Txt(string value,double size,bool bold,string color){
            var t=new TextBlock{Text=value,FontSize=size,FontWeight=bold?FontWeights.SemiBold:FontWeights.Normal,TextTrimming=TextTrimming.CharacterEllipsis,VerticalAlignment=VerticalAlignment.Center};
            t.SetResourceReference(TextBlock.ForegroundProperty,color);return t;
        }
    }
    sealed class Prompt:View {
        public Prompt(Window owner,string heading,string body,string action,bool cancel):base("Dialog.xaml",owner){
            Win.Title=heading;Label("TitleText").Text=heading;Label("BodyText").Text=body;Btn("Accept").Content=action;Show("Cancel",cancel);
        }
        public bool Confirm(){Click("Accept",()=>Win.DialogResult=true);return Win.ShowDialog()==true;}
        public bool Read(Func<string,string> validate){
            Show("Input",true);var box=Get<TextBox>("Input");Win.ContentRendered+=(s,e)=>box.Focus();
            Click("Accept",()=>{string error=validate(box.Text);if(error==null)Win.DialogResult=true;else{Label("Error").Text=error;Show("Error",true);}});
            return Win.ShowDialog()==true;
        }
    }
    // WPF objects returned by workers are always frozen. Only the UI thread updates on-screen images.
    static class Workers {
        static readonly SemaphoreSlim slots=new SemaphoreSlim(2);
        public static async Task<T> Run<T>(Func<T> render, CancellationToken token){
            await slots.WaitAsync(token);try {return await Task.Run(render,token);}finally{slots.Release();}
        }
    }
    sealed class Playback:IDisposable {
        readonly Dictionary<Image,Motion> visible=new Dictionary<Image,Motion>();
        readonly Stopwatch clock=Stopwatch.StartNew();readonly DispatcherTimer timer;
        public Playback(){timer=new DispatcherTimer(DispatcherPriority.Background);timer.Interval=TimeSpan.FromMilliseconds(30);timer.Tick+=Tick;}
        public void Track(Image target,Motion motion){visible[target]=motion;target.Source=motion.At(clock.ElapsedMilliseconds);}
        public void Forget(Image target){visible.Remove(target);}
        public void Clear(){visible.Clear();}
        public void Pause(bool paused){if(paused)timer.Stop();else timer.Start();}
        void Tick(object sender,EventArgs e){long ms=clock.ElapsedMilliseconds;foreach(var row in visible){if(!row.Key.IsVisible)continue;var b=row.Value.At(ms);if(row.Key.Source!=b)row.Key.Source=b;}}
        public void Dispose(){timer.Stop();timer.Tick-=Tick;visible.Clear();}
    }
    sealed class Gallery:View,IDisposable {
        readonly Family family;readonly Slot slot;readonly string original;
        readonly Render render;readonly Playback play=new Playback();readonly List<Art> ordered;
        readonly TextBox search;readonly CheckBox clean;readonly UniformGrid panel;int page,maximum;
        readonly Dictionary<string,Button> nodes=new Dictionary<string,Button>();
        CancellationTokenSource loading=new CancellationTokenSource();bool disposed;
        internal string Selected;
        public Gallery(Window owner,Family family,int index,string key,Render r):base("Gallery.xaml",owner){
            this.family=family;slot=family.steps[index];render=r;original=key;Selected=key=="-"?slot.pick:key;
            Win.Title=family.title+" · 选择表情";Label("TitleText").Text=slot.name+"   /   "+family.title+"  ·  "+family.items.Length+" 张动图";
            search=Get<TextBox>("Search");clean=Get<CheckBox>("Clean");panel=Get<UniformGrid>("Options");
            ordered=new[]{Selected}.Concat(slot.options).Concat(family.items.Select(a=>a.id)).Distinct().Select(id=>family.byId[id]).ToList();
            Click("Default",()=>{Selected=slot.pick;Win.DialogResult=true;});Click("Use",()=>Win.DialogResult=true);
            Click("Prev",()=>Change(-1));Click("Next",()=>Change(1));Click("Clear",()=>{search.Text="";clean.IsChecked=false;Refresh(0);});
            search.TextChanged+=(s,e)=>Refresh(0);clean.Click+=(s,e)=>Refresh(0);
            Win.PreviewKeyDown+=(s,e)=>{if(e.Key==Key.PageUp||e.Key==Key.PageDown){Change(e.Key==Key.PageDown?1:-1);e.Handled=true;}};
            panel.MouseWheel+=(s,e)=>{if(e.Delta!=0){Change(e.Delta<0?1:-1);e.Handled=true;}};
            Win.Loaded+=(s,e)=>play.Pause(false);Win.Closed+=(s,e)=>Dispose();Refresh(0);
        }
        void Change(int direction){if(page+direction>=0&&page+direction<maximum)Refresh(page+direction);}
        void Mark(){
            foreach(var pair in nodes)pair.Value.Tag=pair.Key==Selected?"on":"off";
            bool ok=Selected!=null&&nodes.ContainsKey(Selected);Btn("Use").IsEnabled=ok;
            Label("Selected").Text=ok?Selected+" · "+family.byId[Selected].title:"单击选中，双击使用";
        }
        void Refresh(int index){
            if(disposed)return;loading.Cancel();loading.Dispose();loading=new CancellationTokenSource();play.Clear();panel.Children.Clear();nodes.Clear();page=index;
            string q=search.Text.Trim().ToUpperInvariant();int num;
            if(q.Length>0&&q.Length<4&&int.TryParse(q,out num))q=family.role.Substring(0,1).ToUpperInvariant()+num.ToString("000");
            if(q.Length>1&&q.Length<4&&(q[0]=='L'||q[0]=='B')&&int.TryParse(q.Substring(1),out num))q=q[0]+num.ToString("000");
            Show("Prompt",q.Length==0);
            var result=ordered.Where(a=>(clean.IsChecked!=true||!a.words)&&(a.title+" "+a.id+" "+a.terms+" "+a.tag).ToUpperInvariant().Contains(q)).ToList();
            maximum=(result.Count+7)/8;Btn("Next").IsEnabled=index+1<maximum;Btn("Prev").IsEnabled=index>0;Show("Empty",result.Count==0);
            Label("Counter").Text=(maximum==0?0:index+1)+" / "+maximum+" 页";
            foreach(var a in result.Skip(index*8).Take(8)){
                var b=Tile(a.id+" "+a.title);var grid=new Grid{Margin=new Thickness(5,2,5,3)};
                grid.RowDefinitions.Add(new RowDefinition{Height=GridLength.Auto});grid.RowDefinitions.Add(new RowDefinition());grid.RowDefinitions.Add(new RowDefinition{Height=GridLength.Auto});
                var head=new DockPanel();var tip=Txt(a.id==original?"当前":a.id==slot.pick?"初选":slot.options.Contains(a.id)?"推荐":a.n+" 帧",11,false,"Muted");DockPanel.SetDock(tip,Dock.Right);head.Children.Add(tip);head.Children.Add(Txt(a.id,12,true,"Accent"));grid.Children.Add(head);
                var im=new Image{Margin=new Thickness(3,5,3,6)};Grid.SetRow(im,1);grid.Children.Add(im);
                var title=Txt(a.title,13,true,"Text");title.HorizontalAlignment=HorizontalAlignment.Center;Grid.SetRow(title,2);grid.Children.Add(title);
                b.Content=grid;nodes.Add(a.id,b);panel.Children.Add(b);b.ToolTip=a.title+" · "+a.n+" 帧 · "+a.tag+(a.words?" · 含配字或水印":"");
                b.Click+=(s,e)=>{Selected=a.id;Mark();};b.MouseDoubleClick+=(s,e)=>{Selected=a.id;Win.DialogResult=true;};
                LoadArt(im,a,loading.Token);
            }
            Mark();
        }
        async void LoadArt(Image view,Art a,CancellationToken token){
            try{
                var cover=await Workers.Run(()=>render.Display(a.id,null,null,136,true),token);
                if(token.IsCancellationRequested)return;view.Source=cover.Frames[0];
                var m=await Workers.Run(()=>render.Display(a.id,null,null,a.n>70?144:202,false),token);
                if(!token.IsCancellationRequested)play.Track(view,m);
            }catch(OperationCanceledException){}catch(Exception e){if(!token.IsCancellationRequested)view.ToolTip=e.Message;}
        }
        public void Dispose(){if(disposed)return;disposed=true;loading.Cancel();loading.Dispose();play.Dispose();}
    }
}
