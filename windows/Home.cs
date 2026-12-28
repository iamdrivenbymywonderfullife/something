using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Forms=System.Windows.Forms;

namespace AnimatedPointer {
    sealed partial class Home:View,IDisposable {
        readonly Catalog catalog;readonly Preferences prefs;readonly Render render;readonly DesktopSession session;
        readonly bool testing;readonly Image[] art=new Image[Catalog.StateCount];readonly Button[] cells=new Button[Catalog.StateCount];readonly TextBlock[] subtitles=new TextBlock[Catalog.StateCount];
        readonly int[] indices=new int[2];readonly Playback playback=new Playback();readonly Border stage;readonly Image hero;
        readonly DispatcherTimer debounce=new DispatcherTimer(),seconds=new DispatcherTimer(),saveTimer=new DispatcherTimer();
        readonly Stack<Profile> bearUndo=new Stack<Profile>(),luluUndo=new Stack<Profile>();
        readonly Dictionary<string,Brush> backgrounds=new Dictionary<string,Brush>();
        CancellationTokenSource appLoad=new CancellationTokenSource(),heroLoad=new CancellationTokenSource();
        bool busy,disposed,setting,hover,ready,dirty,started;string themeId,appliedName,appliedKey,currentBackground="Light";
        Cursor live;long timerEnd;readonly Stopwatch elapsed=Stopwatch.StartNew();int currentSide;
        Family F {get{return catalog.Groups[prefs.current];}}
        Profile P {get{return prefs.Active;}}
        Stack<Profile> UndoSet{get{return prefs.current=="bear"?bearUndo:luluUndo;}}
        int Index {get{return indices[prefs.current=="bear"?0:1];}set{indices[prefs.current=="bear"?0:1]=value;}}
        internal Home(Catalog data,IDesktop desktop,bool test):base("Home.xaml",null){
            catalog=data;testing=test;render=new Render(catalog);prefs=data.Load(test);session=new DesktopSession(desktop);session.Expired+=OnExpired;
            Win.Icon=Pic("Logo").Source=Render.FromPng(data.Read("app.png"));
            Pic("BearIcon").Source=render.Display("B011",null,null,84,true).Frames[0];
            Pic("LuluIcon").Source=render.Display("L092",null,null,84,true).Frames[0];
            Pic("ArrowIcon").Source=Render.FromPng(data.Read("tips/bear/01"));
            foreach(var f in new[]{"orange","candy"}){
                var icon=Render.FromPng(data.Read("tips/"+f+"/01"));var crop=new CroppedBitmap(icon,new Int32Rect(0,0,184,184));crop.Freeze();Pic(f=="orange"?"OrangeIcon":"CandyIcon").Source=crop;
            }
            stage=Get<Border>("Stage");hero=Pic("Hero");Backgrounds();SetBackground("Light");
            stage.MouseEnter+=(s,e)=>{hover=true;StageMode();};stage.MouseLeave+=(s,e)=>{hover=false;StageMode();};
            stage.MouseLeftButtonDown+=(s,e)=>{if(!ready)return;var spot=Get<FrameworkElement>("Target");var pos=e.GetPosition(spot);var d=Math.Sqrt(Math.Pow(pos.X-spot.ActualWidth/2,2)+Math.Pow(pos.Y-spot.ActualHeight/2,2));Label("StageText").Text=d<=8?"命中红点  ·  再点一次试试":"距圆心 "+(int)Math.Round(d)+" px  ·  点击红点试试";};
            foreach(string k in new[]{"Light","Dark","GridBg"})Click(k,()=>SetBackground(k));
            MakeCards();
            Click("Bear",()=>FamilyChange("bear"));Click("Lulu",()=>FamilyChange("lulu"));Click("Orange",()=>StyleChange("orange"));Click("Candy",()=>StyleChange("candy"));
            Click("Keep",()=>Pick(P.picks[Index]=="-"?F.steps[Index].pick:"-"));Click("Choose",Choose);
            Click("Reset",()=>{if(busy)return;var next=F.Initial();next.size=P.size;Commit(next);});Click("Undo",Undo);
            Click("Import",Import);Click("Export",Export);Click("Share",Share);Click("Help",Help);
            Click("Trial",()=>Start(true));Click("Apply",()=>Start(false));Click("Restore",Restore);
            var slider=Get<Slider>("Size");slider.ValueChanged+=(s,e)=>{
                if(setting||busy)return;int next=(int)Math.Round(slider.Value);if(next==P.size)return;
                P.size=next;UpdateSize();debounce.Stop();debounce.Start();SaveSoon();Status();
            };
            Click("SizeLabel",()=>slider.Value=95);
            debounce.Interval=TimeSpan.FromMilliseconds(165);debounce.Tick+=(s,e)=>{debounce.Stop();if(!disposed)UpdateView();};
            saveTimer.Interval=TimeSpan.FromMilliseconds(260);saveTimer.Tick+=(s,e)=>Flush();
            seconds.Interval=TimeSpan.FromMilliseconds(170);seconds.Tick+=(s,e)=>Status();
            Win.PreviewKeyDown+=(s,e)=>{
                if(e.Key==Key.Z&&Keyboard.Modifiers==ModifierKeys.Control&&!busy){Undo();e.Handled=true;}
                if(e.Key==Key.Escape&&session.Active){Restore();e.Handled=true;}
            };
            Win.SizeChanged+=(sender,e)=>{Adapt(e.NewSize.Height<670);};
            Win.Closing+=Closing;Win.Closed+=(s,e)=>Dispose();Win.StateChanged+=(s,e)=>{if(Win.WindowState==WindowState.Minimized&&!test)Minimize();};
            Win.IsVisibleChanged+=(s,e)=>playback.Pause(!Win.IsVisible||Win.WindowState==WindowState.Minimized);
            Win.Activated+=(s,e)=>{if(!disposed&&started&&currentSide!=WindowPixels())LoadHero();};
            Win.Loaded+=(s,e)=>{if(!started){started=true;playback.Pause(false);UpdateView();}};
            if(!test)SetupTray();Adapt(Win.Height<670);
        }
        void Adapt(bool small){
            Get<Border>("Top").Padding=new Thickness(22,small?6:11,22,small?6:11);
            Get<Border>("Footer").Padding=new Thickness(22,small?7:12,22,small?7:12);
            Get<Border>("Setup").Margin=new Thickness(21,small?8:14,21,0);
            Get<Border>("Setup").Padding=new Thickness(12,small?4:9,12,small?4:9);
            Get<Grid>("Center").Margin=new Thickness(21,small?8:14,21,small?9:15);
            Get<Border>("Side").Padding=new Thickness(small?10:15,small?9:14,small?10:15,small?9:14);
            Show("Info",!small);
        }
        void MakeCards(){
            var parent=Get<UniformGrid>("Tiles");
            for(int i=0;i<cells.Length;i++){
                int k=i;var s=F.steps[k];var button=Tile(s.name);var grid=new Grid{ClipToBounds=true};
                grid.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(.94,GridUnitType.Star)});
                grid.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(1.02,GridUnitType.Star)});
                var image=new Image{Margin=new Thickness(2,2,5,2),MaxHeight=116,MaxWidth=116};grid.Children.Add(image);
                var info=new StackPanel{VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(4,0,2,0)};Grid.SetColumn(info,1);
                info.Children.Add(Txt(s.name,13,true,"Text"));var sub=Txt("",12,false,"Muted");sub.Margin=new Thickness(0,6,0,0);info.Children.Add(sub);grid.Children.Add(info);
                button.Content=grid;button.Click+=(sender,e)=>Focus(k);button.MouseDoubleClick+=(sender,e)=>{Focus(k);Choose();};
                parent.Children.Add(button);cells[k]=button;art[k]=image;subtitles[k]=sub;
            }
        }
        void Backgrounds(){
            backgrounds["Light"]=BrushOf("#F3F6F3");backgrounds["Dark"]=BrushOf("#243540");
            var group=new DrawingGroup();using(var d=group.Open()){
                d.DrawRectangle(Brushes.White,null,new Rect(0,0,20,20));Brush grey=BrushOf("#E4E9E6");
                d.DrawRectangle(grey,null,new Rect(0,0,10,10));d.DrawRectangle(grey,null,new Rect(10,10,10,10));}
            var bg=new DrawingBrush(group){TileMode=TileMode.Tile,Viewport=new Rect(0,0,20,20),ViewportUnits=BrushMappingMode.Absolute,Stretch=Stretch.Fill};bg.Freeze();backgrounds["GridBg"]=bg;
        }
        void SetBackground(string mode){
            currentBackground=mode;stage.Background=backgrounds[mode];
            foreach(var k in backgrounds.Keys){Btn(k).SetResourceReference(Control.BackgroundProperty,k==mode?"Tint":"White");Btn(k).SetResourceReference(Control.ForegroundProperty,k==mode?"Accent":"Muted");}
            Label("StageText").Foreground=mode=="Dark"?Brushes.White:BrushOf("#51635E");
        }
        void FamilyChange(string role){if(busy||prefs.current==role)return;prefs.current=role;SaveSoon();UpdateView();}
        void StyleChange(string flavor){if(!F.HasStyle(flavor))return;var p=P.Copy();p.style=flavor;Commit(p);}
        void Commit(Profile p){
            if(busy||p.Fingerprint==P.Fingerprint)return;
            UndoSet.Push(P.Copy());prefs.Set(prefs.current,p);SaveSoon();UpdateView();
        }
        void Undo(){if(busy||UndoSet.Count==0)return;prefs.Set(prefs.current,UndoSet.Pop());SaveSoon();UpdateView();}
        void Pick(string id){var p=P.Copy();p.picks[Index]=id;Commit(p);}
        void Choose(){
            if(busy)return;playback.Pause(true);
            try{using(var dialog=new Gallery(Win,F,Index,P.picks[Index],render)){if(dialog.Win.ShowDialog()==true)Pick(dialog.Selected);}}
            finally{playback.Pause(!Win.IsVisible);}
        }
        void SaveSoon(){if(testing)return;dirty=true;saveTimer.Stop();saveTimer.Start();}
        void Flush(){saveTimer.Stop();if(!dirty||testing)return;if(Catalog.Save(prefs))dirty=false;else Note("本次选择尚未保存。可复制方案链接留存。");}
        void UpdateSize(){
            setting=true;Get<Slider>("Size").Value=P.size;setting=false;Btn("SizeLabel").Content=P.size+" px";
            Btn("SizeLabel").ToolTip="界面 "+P.size+" px  ·  系统约 "+Native.Side(P.size)+" 个物理像素。点击重置为 95 px。";
        }
        void UpdateView(){
            if(disposed)return;debounce.Stop();appLoad.Cancel();appLoad.Dispose();appLoad=new CancellationTokenSource();playback.Clear();
            if(themeId!=P.style){Theme(P.style);themeId=P.style;SetBackground(currentBackground);}
            UpdateSize();bool bear=prefs.current=="bear";
            Toggle("Bear",bear);Toggle("Lulu",!bear);Show("Original",bear);Show("Flavors",!bear);Toggle("Orange",P.style=="orange");Toggle("Candy",P.style=="candy");
            Label("Count").Text="已选 "+P.Count+" / "+F.steps.Length+" 项";
            Btn("Undo").IsEnabled=UndoSet.Count>0;Btn("Reset").IsEnabled=P.style!=F.DefaultStyle||!F.steps.Select(t=>t.pick).SequenceEqual(P.picks);
            var active=P.Copy();var family=F;
            for(int i=0;i<cells.Length;i++){
                string key=active.picks[i];var s=family.steps[i];bool keep=key=="-";
                subtitles[i].Text=keep?"保留原样":key;
                cells[i].ToolTip=s.name+" · "+(keep?"系统原指针":family.byId[key].title)+"\n单击预览，双击换表情";
                art[i].MaxWidth=art[i].MaxHeight=keep?58:116;
                art[i].Source=render.Display(key,active,s,100,true).Frames[0];
            }
            Focus(Index);Status();
            for(int i=0;i<cells.Length;i++)if(active.picks[i]!="-")AnimateTile(family,active,i,appLoad.Token);
        }
        async void AnimateTile(Family f,Profile p,int index,CancellationToken token){
            try{
                var s=f.steps[index];var key=p.picks[index];int resolution=f.byId[key].n>80?104:148;
                var m=await Workers.Run(()=>render.Display(key,p,s,resolution,false),token);
                if(!token.IsCancellationRequested&&!disposed)playback.Track(art[index],m);
            }catch(OperationCanceledException){}catch(Exception ex){if(!token.IsCancellationRequested)Note(ex.Message);}
        }
        void Focus(int k){if(busy)return;Index=k;for(int i=0;i<cells.Length;i++)cells[i].Tag=i==k?"on":"off";LoadHero();}
        int WindowPixels(){var source=PresentationSource.FromVisual(Win);return source==null?Native.Side(P.size):Math.Max(32,Math.Min(256,(int)Math.Round(P.size*source.CompositionTarget.TransformToDevice.M11,MidpointRounding.AwayFromZero)));}
        void ResetCursor(){stage.ClearValue(FrameworkElement.CursorProperty);ready=false;if(live!=null){live.Dispose();live=null;}}
        async void LoadHero(){
            heroLoad.Cancel();heroLoad.Dispose();heroLoad=new CancellationTokenSource();var token=heroLoad.Token;
            playback.Forget(hero);ResetCursor();var f=F;var p=P.Copy();int index=Index;var s=f.steps[index];string key=p.picks[index];bool keep=key=="-";int side=WindowPixels();currentSide=side;
            Label("StateName").Text=s.n+"   "+s.name;Label("ItemId").Text=keep?"原样":key;
            Label("ArtTitle").Text=keep?"系统原指针":f.byId[key].title;
            Label("Info").Text=keep?"此项不会被替换":f.byId[key].n+" 帧  ·  "+(f.byId[key].ms/1000.0).ToString("0.##")+" 秒  ·  "+f.byId[key].tag;
            Label("Tip").Text=keep?s.purpose:s.purpose+"  ·  点击位置在"+p.Tip(s);
            Btn("Keep").Content=keep?"恢复本格初选":"保留原指针";Btn("Choose").Content="换表情  ·  "+f.items.Length;
            hero.MaxHeight=hero.MaxWidth=keep?88:300;
            hero.Source=render.Display(key,p,s,keep?48:224,true).Frames[0];StageMode();if(keep)return;
            try{
                var native=await Workers.Run(()=>render.Compile(f,p,index,side),token);
                if(token.IsCancellationRequested||disposed)return;live=Native.Preview(native);stage.Cursor=live;ready=true;StageMode();
                int resolution=f.byId[key].n>80?210:304;
                var m=await Workers.Run(()=>render.Display(key,p,s,resolution,false),token);
                if(!token.IsCancellationRequested&&!disposed)playback.Track(hero,m);
            }catch(OperationCanceledException){}catch(Exception ex){if(!token.IsCancellationRequested){Note(ex.Message);Label("StageText").Text="预览加载失败，请尝试其他尺寸";}}
        }
        void StageMode(){
            bool trial=hover&&ready;Show("Hero",!trial);Show("Rings",trial);
            Label("StageText").Text=trial?"瞄准红点，点击试试":ready?"移入这里，试用当前指针":P.picks[Index]=="-"?"当前保留系统指针":"正在载入动态指针…";
        }
    }
}
