using System;
using System.Reflection;
using System.Threading;
using System.Windows;
using System.Windows.Threading;

[assembly: AssemblyTitle("动态鼠标")]
[assembly: AssemblyDescription("自嘲熊与水豚噜噜 · Windows 动态指针预览与切换")]
[assembly: AssemblyProduct("动态鼠标")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]
namespace AnimatedPointer {
    static class Program {
        public static Application Bootstrap(){
            var app=new Application{ShutdownMode=ShutdownMode.OnMainWindowClose};
            SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(app.Dispatcher));
            app.Resources=(ResourceDictionary)View.Load("Palette.xaml");return app;
        }
        [STAThread] public static int Main(string[] args){
            if(args.Length>0&&args[0]=="--recovery")return Recovery.Watch(args,Native.Restore);
            bool unique;
            using(var mutex=new Mutex(true,"Local\\BearLuluPointerStudio-v1",out unique)){
                if(!unique){MessageBox.Show("动态鼠标已经在运行。请双击任务栏通知区域里的绿色指针图标打开。","动态鼠标",MessageBoxButton.OK,MessageBoxImage.Information);return 0;}
                try{
                    var app=Bootstrap();
                    using(var catalog=new Catalog())using(var home=new Home(catalog,new WindowsDesktop(),false)){
                        app.DispatcherUnhandledException+=(s,e)=>{e.Handled=true;try{home.Dispose();}catch{}MessageBox.Show(e.Exception.Message,"动态鼠标 · 发生错误",MessageBoxButton.OK,MessageBoxImage.Error);app.Shutdown(1);};
                        app.SessionEnding+=(s,e)=>{try{home.Dispose();}catch{}};
                        return app.Run(home.Win);
                    }
                }catch(Exception e){MessageBox.Show(e.GetBaseException().Message,"动态鼠标 · 无法启动",MessageBoxButton.OK,MessageBoxImage.Error);return 1;}
                finally{mutex.ReleaseMutex();}
            }
        }
    }
}
