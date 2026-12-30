using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

static class Launcher {
    [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr FindWindow(string kind,string title);
    [DllImport("user32.dll")]static extern bool PostMessage(IntPtr h,uint message,IntPtr w,IntPtr l);
    [DllImport("user32.dll")]static extern bool IsWindow(IntPtr h);
    [STAThread]
    static int Main(string[] args) {
        try {
            string root=AppDomain.CurrentDomain.BaseDirectory;
            string runtime=Path.Combine(root,"runtime");
            foreach(string file in new[]{"UsageWidget.ps1","ResetAlerts.ps1","reset-x.js","reset-scan.cjs","UsageChart.ps1","WidgetPlacement.cs","usage-chart.cjs","Install-Autostart.ps1","Watch-ChatGPT.ps1","usage-reader.cjs","codex-runtime.cjs","runtime\\node.exe"})
                if(!File.Exists(Path.Combine(root,file)))throw new FileNotFoundException("앱 파일이 없습니다. ZIP 전체를 풀거나 설치 프로그램으로 다시 설치해 주세요.",file);
            string mode=args.Length>0?args[0]:"";
            if(mode=="--self-test"){Console.WriteLine("Windows package files verified");return 0;}
            string script=mode=="--watch"?"Watch-ChatGPT.ps1":mode=="--enable-autostart"||mode=="--disable-autostart"||mode=="--shutdown"?"Install-Autostart.ps1":"UsageWidget.ps1";
            string powershell=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),"WindowsPowerShell\\v1.0\\powershell.exe");
            var info=new ProcessStartInfo(powershell,"-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File \""+Path.Combine(root,script)+"\""+(mode=="--disable-autostart"||mode=="--shutdown"?" -Uninstall":""));
            info.UseShellExecute=false;info.CreateNoWindow=true;info.WorkingDirectory=root;
            info.EnvironmentVariables["PATH"]=runtime+";"+(Environment.GetEnvironmentVariable("PATH")??"");
            info.EnvironmentVariables["CHATGPT_USAGE_WIDGET_DATA_DIR"]=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"ChatGPTUsageWidget");
            var child=Process.Start(info);
            if(mode=="--enable-autostart"||mode=="--disable-autostart"||mode=="--shutdown"){
                child.WaitForExit();
                if(mode=="--shutdown"){
                    var window=FindWindow(null,"ChatGPT Work 사용량");
                    if(window!=IntPtr.Zero){PostMessage(window,16,IntPtr.Zero,IntPtr.Zero);for(int i=0;i<50&&IsWindow(window);i++)Thread.Sleep(100);}
                }
                return child.ExitCode;
            }
            if(mode==""){
                bool host=false;
                foreach(string name in new[]{"ChatGPT","Codex"})foreach(var process in Process.GetProcessesByName(name))using(process){if(process.MainWindowHandle!=IntPtr.Zero)host=true;}
                if(!host)MessageBox.Show("위젯을 실행했습니다. ChatGPT 또는 Codex 데스크톱 창을 열면 작은 사용량 표시가 나타납니다.","ChatGPT Usage Widget",MessageBoxButtons.OK,MessageBoxIcon.Information);
            }
            return 0;
        }catch(Exception error){MessageBox.Show(error.Message,"ChatGPT Usage Widget",MessageBoxButtons.OK,MessageBoxIcon.Error);return 1;}
    }
}
