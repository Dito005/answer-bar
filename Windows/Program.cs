using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using Microsoft.Win32;
namespace AnswerBar;

static class Program
{
    [STAThread]
    static int Main(string[] args){
        if(args.Length>0 && args[0].StartsWith("chrome-extension://")){
            if(args[0]!=Bridge.Origin)return 1;
            try{Bridge.Serve().GetAwaiter().GetResult();}catch(IOException){}
            return 0;
        }
        ApplicationConfiguration.Initialize();
        if(args.Contains("--test"))return Checks.Run();
        try{
            using var mutex=new Mutex(true,@"Local\AnswerBar.Windows",out bool first);
            if(!first){MessageBox.Show("Answer Bar is already running. Check the hidden icons next to the clock.");return 0;}
            Bridge.Register();
            using var context=new Tray();
            Application.Run(context);
            return 0;
        }catch(Exception e){MessageBox.Show(e.Message,"Answer Bar");return 1;}
    }
}
sealed class Tray : ApplicationContext
{
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window,out uint pid);
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);
    readonly NotifyIcon tray=new();
    readonly Control dispatcher=new();
    readonly System.Windows.Forms.Timer timer=new(){Interval=80};
    readonly Dictionary<string,Icon> icons=new();
    readonly ToolStripMenuItem mode=new("Enable Shift mode");
    readonly KeysMonitor keys;
    CancellationTokenSource? request;
    bool enabled,dialog;
    string last="No result yet.",copy="",progress="";
    long until;
    TcpListener? server;
    string? practice;
    static string Files=>Path.Combine(Bridge.Root,"references.json");
    static string[] Documents()=>File.Exists(Files)?JsonSerializer.Deserialize<string[]>(File.ReadAllText(Files))??[]:[];
    static bool Chrome(IntPtr h){
        GetWindowThreadProcessId(h,out var id);
        try{using var p=Process.GetProcessById((int)id);return p.ProcessName.Equals("chrome",StringComparison.OrdinalIgnoreCase);}catch{return false;}
    }
    public Tray(){
        _=dispatcher.Handle;
        var menu=new ContextMenuStrip();
        tray.ContextMenuStrip=menu;
        mode.Click+=(_,_)=>Toggle();
        menu.Items.Add(mode);
        void Add(string name,Action fn)=>menu.Items.Add(name,null,(_,_)=>{try{fn();}catch(Exception e){Error(e.Message);}});
        Add("Last result or error",()=>MessageBox.Show(last,"Answer Bar"));
        Add("Copy last answer",Copy);
        Add("Practice quiz",Practice);
        Add("Answer screenshot",()=>Start("screen"));
        Add("Answer clipboard",()=>Start("clipboard"));
        Add("Settings…",Settings);
        Add("Chrome extension folder",()=>Open(Bridge.Folder));
        Add("Quit",ExitThread);
        tray.MouseClick+=(_,e)=>{if(e.Button==MouseButtons.Left){if(copy.Length>0)Copy();else Settings();}};
        keys=new KeysMonitor(action=>dispatcher.BeginInvoke(new Action(()=>Start(action))));
        timer.Tick+=(_,_)=>Tick();
        timer.Start();Idle();tray.Visible=true;
        if(!File.Exists(Path.Combine(Bridge.Root,"credential.bin")))dispatcher.BeginInvoke(new Action(Settings));
    }
    static void Open(string path)=>Process.Start(new ProcessStartInfo(path){UseShellExecute=true});
    public static Icon Draw(string mark,int alpha=255){
        using var image=new Bitmap(32,32);
        using var g=Graphics.FromImage(image);
        g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        g.TextRenderingHint=System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        if(mark is "on" or "off" or "error"){
            using var brush=new SolidBrush(Color.FromArgb(alpha,mark=="on"?Color.White:mark=="off"?Color.Gray:Color.Orange));
            g.FillEllipse(brush,7,7,18,18);g.DrawEllipse(Pens.DimGray,7,7,18,18);
        }else{
            using var font=new Font("Segoe UI Symbol",26,FontStyle.Bold,GraphicsUnit.Pixel);
            using var fmt=new StringFormat{Alignment=StringAlignment.Center,LineAlignment=StringAlignment.Center,FormatFlags=StringFormatFlags.NoWrap};
            foreach(int x in new[]{-1,1})foreach(int y in new[]{-1,1})g.DrawString(mark,font,Brushes.Black,new RectangleF(x-4,y-4,40,40),fmt);
            g.DrawString(mark,font,Brushes.White,new RectangleF(-4,-4,40,40),fmt);
        }
        var h=image.GetHicon();
        try{using var original=Icon.FromHandle(h);return (Icon)original.Clone();}finally{DestroyIcon(h);}
    }
    void Show(string mark,string tip,int alpha=255){
        var k=mark+alpha;
        if(!icons.TryGetValue(k,out var icon))icons[k]=icon=Draw(mark,alpha);
        if(tray.Icon!=icon)tray.Icon=icon;
        tray.Text=tip.Length>120?tip[..119]+"…":tip;
    }
    string Dot=>enabled?"on":"off";
    void Idle(){until=0;Show(Dot,enabled?"Answer Bar · Tap Shift in Chrome":"Answer Bar · Ctrl + Alt + Windows");}
    void Tick(){
        long t=Environment.TickCount64;
        if(request!=null)Show(Dot,progress,175+8*(int)Math.Round(5+5*Math.Cos(t*Math.PI/650)));
        else if(until>0&&t>=until)Idle();
    }
    void Toggle(){
        enabled=!enabled;mode.Checked=enabled;
        request?.Cancel();request=null;Idle();
    }
    void Error(string reason){last=reason;copy="";Show("error",reason);until=Environment.TickCount64+6000;}
    void Copy(){try{if(copy!="")Clipboard.SetText(copy);}catch{Error("Clipboard busy. Try again.");}}
    void Start(string command){
        if(dialog)return;
        if(command=="toggle"){Toggle();return;}
        if(request!=null)return;
        var window=GetForegroundWindow();
        if(command=="shift"&&(!enabled||!Chrome(window)))return;
        _=Run(command,window);
    }
    async Task Run(string command,IntPtr window){
        using var current=new CancellationTokenSource(95000);
        request=current;copy="";progress="Answer Bar";Tick();
        var ct=current.Token;
        try{
            string key=Engine.Key;
            if(key=="")throw new Exception("Add your OpenRouter key in Settings.");
            string? text=null;byte[]? image=null;JsonElement? audio=null;
            if(command=="shift"){
                audio=await Bridge.Query(s=>progress=s,ct);
                ct.ThrowIfCancellationRequested();
                if(GetForegroundWindow()!=window||!Chrome(window))throw new Exception("Return to the original Chrome window and retry.");
            }
            if(command is "selection" or "note"){
                await Task.Delay(100,ct);
                uint before=GetClipboardSequenceNumber();
                SendKeys.SendWait("^c");
                for(int i=0;i<20&&before==GetClipboardSequenceNumber();i++)await Task.Delay(35,ct);
                if(before!=GetClipboardSequenceNumber()&&Clipboard.ContainsText())text=Clipboard.GetText();
                if(command=="note"){
                    string note=Microsoft.VisualBasic.Interaction.InputBox("What should Answer Bar consider?","Answer Bar");
                    if(note==""){Idle();return;}
                    text=text+"\n"+note;
                }
                if(string.IsNullOrWhiteSpace(text))throw new Exception("Highlight your question first.");
            }else if(command=="clipboard"){
                if(Clipboard.ContainsImage()){using var img=Clipboard.GetImage()!;image=Encode(img);}
                else if(Clipboard.ContainsText())text=Clipboard.GetText();
                else throw new Exception("Copy a question or image first.");
            }else if(audio==null){
                var r=Screen.FromPoint(Cursor.Position).Bounds;
                using var bmp=new Bitmap(r.Width,r.Height);
                using(var g=Graphics.FromImage(bmp))g.CopyFromScreen(r.Location,Point.Empty,r.Size);
                image=Encode(bmp);
            }
            string notes=command=="shift"?"":References();
            var result=await Engine.Solve(key,text,image,audio,notes,ct);
            if(request!=current)return;
            last=result.Detail;copy=result.Value;
            if(result.Display=="✓"){
                Clipboard.SetText(copy);
                if(Clipboard.GetText()!=copy)throw new Exception("Clipboard verification failed.");
            }
            Show(result.Display,last);until=Environment.TickCount64+8000;
        }catch(Exception e){
            if(request==current)Error(e is OperationCanceledException?"Request timed out.":e is JsonException?"Unreadable response. Retry with the full question visible.":e.Message);
        }finally{if(request==current)request=null;}
    }
    [DllImport("user32.dll")]static extern uint GetClipboardSequenceNumber();
    static byte[] Encode(Image img){
        using var ms=new MemoryStream();
        double scale=Math.Min(1,2400.0/Math.Max(img.Width,img.Height));
        using var bmp=new Bitmap(img,Math.Max(1,(int)(img.Width*scale)),Math.Max(1,(int)(img.Height*scale)));
        bmp.Save(ms,ImageFormat.Jpeg);return ms.ToArray();
    }
    static string References(){
        var sb=new StringBuilder();
        foreach(var path in Documents().Where(File.Exists)){
            if(sb.Length>=16000)break;
            switch(Path.GetExtension(path).ToLowerInvariant()){
                case ".pdf":
                    using(var pdf=UglyToad.PdfPig.PdfDocument.Open(path))foreach(var page in pdf.GetPages()){sb.AppendLine(page.Text);if(sb.Length>=16000)break;}
                    break;
                case ".rtf":using(var box=new RichTextBox()){box.LoadFile(path);sb.AppendLine(box.Text);}break;
                case ".md":case ".txt":sb.AppendLine(File.ReadAllText(path));break;
            }
        }
        return sb.ToString(0,Math.Min(sb.Length,16000));
    }
    void Settings(){
        if(dialog)return;
        dialog=true;
        try{
            using var f=new Form{Text="Answer Bar · Settings",ClientSize=new Size(500,360),StartPosition=FormStartPosition.CenterScreen,FormBorderStyle=FormBorderStyle.FixedDialog,MaximizeBox=false,MinimizeBox=false};
            var key=new TextBox{UseSystemPasswordChar=true,Width=460,Left=20,Top=42,PlaceholderText="OpenRouter API key",Text=Engine.Key};
            var files=new ListBox{Left=20,Top=147,Width=460,Height=100,HorizontalScrollbar=true};
            files.Items.AddRange(Documents());
            f.Controls.AddRange([key,files,new Label{Text="OpenRouter API key",AutoSize=true,Top=17,Left=20},
                new Label{Text="Shift sends audio or the screen to OpenRouter. Other shortcuts may also send the reference files listed below. API charges may apply.",Left=20,Top=84,Width=460,Height=58}]);
            void ButtonAt(string title,int x,int y,Action click){
                var b=new Button{Text=title,Top=y,Left=x,Width=142,Height=32};
                b.Click+=(_,_)=>click();f.Controls.Add(b);
            }
            ButtonAt("Add files",20,252,()=>{
                using var open=new OpenFileDialog{Multiselect=true,Filter="Documents|*.txt;*.pdf;*.md;*.rtf"};
                if(open.ShowDialog()==DialogResult.OK)foreach(var path in open.FileNames)if(!files.Items.Contains(path))files.Items.Add(path);
            });
            ButtonAt("Remove",172,252,()=>{if(files.SelectedIndex>=0)files.Items.RemoveAt(files.SelectedIndex);});
            ButtonAt("Chrome folder",20,307,()=>Open(Bridge.Folder));
            ButtonAt("Save",338,307,()=>f.DialogResult=DialogResult.OK);
            if(f.ShowDialog()==DialogResult.OK){
                Engine.Key=key.Text.Trim();
                File.WriteAllText(Files,JsonSerializer.Serialize(files.Items.Cast<string>().ToArray()));
            }
        }catch(Exception e){Error(e.Message);}finally{dialog=false;}
    }
    void Practice(){
        if(server==null){
            server=new TcpListener(IPAddress.Loopback,0);
            server.Start();
            practice="http://127.0.0.1:"+((IPEndPoint)server.LocalEndpoint).Port+"/";
            var listener=server;
            _=Task.Run(async()=>{
                var body=Encoding.UTF8.GetBytes(Bridge.Resource("Practice"));
                while(true){
                    try{
                        using var client=await listener.AcceptTcpClientAsync();
                        using var stream=client.GetStream();
                        using var reader=new StreamReader(stream);
                        using var limit=new CancellationTokenSource(3000);
                        var line=await reader.ReadLineAsync(limit.Token);
                        while(!string.IsNullOrEmpty(await reader.ReadLineAsync(limit.Token))){}
                        if(line?.StartsWith("GET / HTTP/")!=true)continue;
                        await stream.WriteAsync(Encoding.ASCII.GetBytes($"HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {body.Length}\r\nConnection: close\r\n\r\n"));
                        await stream.WriteAsync(body);
                    }catch(OperationCanceledException){}catch(IOException){}catch{break;}
                }
            });
        }
        Open(practice!);
    }
    protected override void ExitThreadCore(){
        request?.Cancel();request=null;server?.Stop();timer.Dispose();keys.Dispose();
        tray.Visible=false;tray.Dispose();dispatcher.Dispose();
        foreach(var icon in icons.Values)icon.Dispose();
        base.ExitThreadCore();
    }
}
