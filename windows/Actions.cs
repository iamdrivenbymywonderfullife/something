using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using Forms=System.Windows.Forms;
using Microsoft.Win32;

namespace AnimatedPointer {
    sealed partial class Home {
        Forms.NotifyIcon tray;Forms.ToolStripMenuItem trayRestore;System.Drawing.Icon appIcon;
        string idleNote;long until;readonly DispatcherTimer noteTimer=new DispatcherTimer();
        void SetupTray(){
            appIcon=System.Drawing.Icon.ExtractAssociatedIcon(System.Reflection.Assembly.GetExecutingAssembly().Location);
            var menu=new Forms.ContextMenuStrip();menu.Items.Add("打开动态鼠标",null,(s,e)=>OpenWindow());
            trayRestore=new Forms.ToolStripMenuItem("恢复原指针",null,(s,e)=>Restore()){Enabled=false};menu.Items.Add(trayRestore);
            menu.Items.Add(new Forms.ToolStripSeparator());menu.Items.Add("退出并恢复",null,(s,e)=>Win.Close());
            tray=new Forms.NotifyIcon{Icon=appIcon,Text="动态鼠标 · 双击打开",ContextMenuStrip=menu,Visible=false};tray.DoubleClick+=(s,e)=>OpenWindow();
            noteTimer.Interval=TimeSpan.FromMilliseconds(4200);noteTimer.Tick+=(s,e)=>{noteTimer.Stop();idleNote=null;Status();};
        }
        void OpenWindow(){if(disposed)return;Win.Show();Win.WindowState=WindowState.Normal;Win.Activate();playback.Pause(false);if(tray!=null)tray.Visible=session.Active;}
        void Minimize(){if(tray==null||disposed)return;tray.Visible=true;Win.Hide();playback.Pause(true);}
        void Note(string message){if(disposed)return;idleNote=message;until=elapsed.ElapsedMilliseconds+4200;Label("Message").Text=message;Label("Message").ToolTip=message;if(!testing){noteTimer.Stop();noteTimer.Start();}}
        void Status(){
            if(disposed)return;bool active=session.Active,trying=active&&timerEnd>0;
            if(!active&&timerEnd>0){seconds.Stop();timerEnd=0;}
            string status=trying?"全局试用中  ·  "+Math.Max(0,(int)Math.Ceiling((timerEnd-elapsed.ElapsedMilliseconds)/1000.0))+" 秒":active?"已应用":"仅预览";
            Label("StateText").Text=status;Btn("Restore").IsEnabled=active&&!busy;Btn("Apply").IsEnabled=!busy&&P.Count>0&&(!active||trying||appliedKey!=P.Fingerprint);
            Btn("Trial").IsEnabled=!busy&&!active&&P.Count>0;Btn("Trial").ToolTip=active?"先恢复原指针，再开始新试用。":"暂时替换 Windows 指针，15 秒后自动恢复。";
            Btn("Export").IsEnabled=!busy&&P.Count>0;
            if(tray!=null){tray.Visible=active||!Win.IsVisible;tray.Text=active?"动态鼠标 · "+appliedName:"动态鼠标 · 双击打开";trayRestore.Enabled=active&&!busy;}
            string summary=F.title+"  ·  "+P.Caption+"  ·  "+P.size+" px";
            Label("Summary").Text=active?"正在使用    "+appliedName:summary;
            string message=active?(trying?"试用到时自动恢复。按 Esc 可提前结束。":appliedKey==P.Fingerprint?"最小化到托盘继续使用。关闭程序会恢复原指针。":"当前编辑已变更，点击「应用到 Windows」才会切换。"):
                "点击状态可预览，双击换表情。只有全局试用或应用才会更改指针。";
            if(!string.IsNullOrEmpty(idleNote)&&elapsed.ElapsedMilliseconds<until)message=idleNote;
            if(busy)message=Btn("Apply").Content.ToString()=="正在生成…"?"正在生成并校验动态光标，请稍候。":"正在打包光标及方案清单…";
            Label("Message").Text=message;Label("Message").ToolTip=message;
        }
        void LockEditor(bool value,bool exporting){
            busy=value;Get<FrameworkElement>("Setup").IsEnabled=!value;Get<FrameworkElement>("Center").IsEnabled=!value;
            foreach(string k in new[]{"Share","Help","Import"})Btn(k).IsEnabled=!value;
            Btn("Apply").Content=value&&!exporting?"正在生成…":"应用到 Windows";Btn("Export").Content=value&&exporting?"导出中…":"导出光标";Status();
        }
        void Error(string heading,Exception error){if(disposed)return;var prompt=new Prompt(Win,heading,error.GetBaseException().Message,"知道了",false);prompt.Confirm();}
        void Help(){
            new Prompt(Win,"使用动态鼠标",
             "选套装后，单击一种鼠标状态，在右边移入鼠标试用。双击状态可换表情。大小可调至 128 px，点右侧数字回到 95 px。\n\n"+
             "「全局试用」持续 15 秒。正式应用后可最小化到托盘。双击托盘图标返回，按 Esc 或点「恢复原指针」即可还原。关闭或重启后恢复，不改写系统指针方案。\n\n"+
             "自嘲熊使用 Windows 原指针图形，蓝环为静态示意。噜噜可选橘叶或糖棒的尖端点击。可试拖窗口的四边和四角。位置和人员选择保留原样。自绘光标、游戏及系统安全界面可能不会跟随切换。\n\n"+
             "本机缩放 "+(int)Math.Round(Native.Dpi*100.0/96)+"%，当前光标文件为 "+Native.Side(P.size)+" × "+Native.Side(P.size)+" 物理像素。多屏或系统限制可能影响显示。\n\n"+
             "选图只存本机。网页分享链接或清单可以导入。导出 ZIP 含原生 .ani 文件与来源，素材权利归原作者。", "知道了",false).Confirm();
        }
        void Import(){
            Family imported=null;Profile plan=null;
            var d=new Prompt(Win,"导入方案","从网页的「分享导出」复制方案链接或完整清单，粘贴到下方。导入只更新对应套装的预览，可以撤销。","导入预览",true);
            if(!d.Read(input=>{try{plan=catalog.Import(input,out imported);return null;}catch(Exception e){return e.Message;}}))return;
            prefs.current=imported.role;UndoSet.Push(P.Copy());prefs.Set(imported.role,plan);Index=0;SaveSoon();UpdateView();Note("已导入 "+F.title+"的选图，尚未应用到系统。");
        }
        void Share(){try{Clipboard.SetText(P.Link(F));Note("方案链接已复制，可在浏览器打开，或粘贴到另一台电脑的工具中。");}catch(Exception e){Error("复制失败",e);}}
        async void Export(){
            if(busy||P.Count==0)return;var p=P.Copy();var f=F;
            var save=new SaveFileDialog{Title="导出 Windows 动态光标",Filter="ZIP 压缩文件 (*.zip)|*.zip",FileName=f.title+"-"+p.Caption+"-"+p.size+"px.zip",AddExtension=true,DefaultExt=".zip",OverwritePrompt=true};
            if(save.ShowDialog(Win)!=true)return;string path=save.FileName;int side=Native.Side(p.size);LockEditor(true,true);
            try{await Task.Run(()=>Exporter.Save(path,f,p,side,render));Note("已导出 "+p.Count+" 个动态光标和方案清单。  "+path);}
            catch(Exception ex){Error("导出失败",ex);}finally{if(!disposed)LockEditor(false,false);}
        }
        async void Start(bool trial){
            if(busy||P.Count==0||testing||disposed)return;if(trial&&session.Active)return;
            var p=P.Copy();var f=F;int side=Native.Side(p.size);string name=f.title+" · "+p.Caption+" · "+p.size+" px";
            string detail=name+"\n将替换 "+p.Count+" 个 Windows 鼠标状态，另外 "+(17-p.Count)+" 项保持原样。\n\n"+
                (trial?"试用 15 秒后会自动恢复。也可以在本窗口按 Esc 提前结束。":"最小化后在托盘继续运行。点「恢复原指针」或退出程序，就会重新载入 Windows 保存的指针。不会改写系统指针方案或设置开机启动。");
            var prompt=new Prompt(Win,trial?"开始 15 秒全局试用？":"应用到 Windows？",detail,trial?"开始试用":"确认应用",true);
            if(!prompt.Confirm()||disposed)return;
            LockEditor(true,false);idleNote=null;
            try {
                using(var prepared=await Task.Run(()=>Prepared.Build(f,p,render,side))){
                    if(disposed)return;
                    session.Begin(prepared,trial?15000:0);
                }
                appliedKey=p.Fingerprint;appliedName=name;timerEnd=trial?elapsed.ElapsedMilliseconds+15000:0;
                if(trial)seconds.Start();else seconds.Stop();
            }catch(Exception e){Error("未能应用指针",e);}finally{if(!disposed)LockEditor(false,false);}
        }
        void Restore(){
            if(!session.Active||disposed)return;
            try {session.Stop();seconds.Stop();timerEnd=0;Note("已恢复 Windows 保存的指针。选图仍保留在本机。");Status();}
            catch(Exception e){Error("恢复未完成",e);}
        }
        void OnExpired(Exception error){
            if(disposed||Win.Dispatcher.HasShutdownStarted)return;
            Win.Dispatcher.BeginInvoke(new Action(()=>{
                if(disposed)return;
                if(error==null&&session.Active)return;
                timerEnd=0;seconds.Stop();
                if(error!=null)Error("试用恢复失败",error);else Note("15 秒试用已结束，Windows 原指针已恢复。");Status();
            }));
        }
        void Closing(object sender,CancelEventArgs e){
            if(busy&&!disposed){e.Cancel=true;Note("请等待当前操作完成。");return;}
            if(session.Active){try{session.Stop();}catch(Exception ex){e.Cancel=true;Error("请先恢复系统指针",ex);}}
        }
        public void Dispose(){
            if(disposed)return;disposed=true;
            try{session.Expired-=OnExpired;session.Dispose();}finally{
                appLoad.Cancel();heroLoad.Cancel();appLoad.Dispose();heroLoad.Dispose();playback.Dispose();
                debounce.Stop();seconds.Stop();noteTimer.Stop();Flush();ResetCursor();
                if(tray!=null){tray.Visible=false;tray.ContextMenuStrip.Dispose();tray.Dispose();}if(appIcon!=null)appIcon.Dispose();
            }
        }
    }
}
