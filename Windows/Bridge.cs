using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Security.Cryptography;
using Microsoft.Win32;

namespace AnswerBar;

static class Bridge
{
    const string Host = "com.adeel.answerbar.audio";
    const int Limit = 16000000;
    static string Pipe => Host + "." + Environment.UserName;
    public static readonly string Root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"AnswerBar");
    public static string Folder => Path.Combine(Root,"Chrome");
    public static string Resource(string name)
    {
        using var reader = new StreamReader(typeof(Bridge).Assembly.GetManifestResourceStream(name)!);
        return reader.ReadToEnd();
    }
    static string Public => string.Concat(Resource("public.pem").Split('\n').Where(s=>!s.StartsWith('-'))).Trim();
    public static string Origin => "chrome-extension://" + string.Concat(Convert.ToHexString(SHA256.HashData(Convert.FromBase64String(Public)))[..32].Select(c=>(char)('a'+Convert.ToInt32(c.ToString(),16)))) + "/";
    public static void Register()
    {
        Directory.CreateDirectory(Folder);
        foreach(var name in new[]{"worker.js","offscreen.html","scan.js","audio.js"})
            File.WriteAllText(Path.Combine(Folder,name),Resource("Chrome/"+name));
        var manifest=JsonNode.Parse(Resource("Chrome/manifest.json"))!;
        manifest["key"]=Public;
        File.WriteAllText(Path.Combine(Folder,"manifest.json"),manifest.ToJsonString());
        string file=Path.Combine(Root,Host+".json");
        File.WriteAllText(file,JsonSerializer.Serialize(new {name=Host,description="Answer Bar Audio",path=Environment.ProcessPath,type="stdio",allowed_origins=new[]{Origin}}));
        using var key=Registry.CurrentUser.CreateSubKey(@"Software\Google\Chrome\NativeMessagingHosts\"+Host);
        key.SetValue("",file);
    }

    public static async Task Write(Stream output,byte[] data,CancellationToken ct)
    {
        if(data.Length>Limit)throw new InvalidDataException();
        await output.WriteAsync(BitConverter.GetBytes(data.Length),ct);
        await output.WriteAsync(data,ct);
        await output.FlushAsync(ct);
    }
    public static async Task<byte[]> Read(Stream input,CancellationToken ct)
    {
        var head=new byte[4];
        await input.ReadExactlyAsync(head,ct);
        int count=BitConverter.ToInt32(head);
        if(count is <1 or >Limit)throw new InvalidDataException();
        var data=new byte[count];
        await input.ReadExactlyAsync(data,ct);
        return data;
    }
    // Chrome launches the executable again with its extension origin as argv[1].
    public static async Task Serve()
    {
        using var input=Console.OpenStandardInput();
        using var output=Console.OpenStandardOutput();
        Task<byte[]> Next()=>Task.Run(()=>Read(input,default));
        var read=Next();
        while(true)
        {
            using var pipe=new NamedPipeServerStream(Pipe,PipeDirection.Out,1,PipeTransmissionMode.Byte,PipeOptions.Asynchronous|PipeOptions.CurrentUserOnly);
            var wait=pipe.WaitForConnectionAsync();
            while(await Task.WhenAny(wait,read)==read){await read;read=Next();}
            await wait;
            var id=Guid.NewGuid().ToString("N");
            await Write(output,JsonSerializer.SerializeToUtf8Bytes(new{id}),default);
            try
            {
                using var timeout=new CancellationTokenSource(50000);
                while(true)
                {
                    var data=await read.WaitAsync(timeout.Token);
                    read=Next();
                    using var doc=JsonDocument.Parse(data);
                    var root=doc.RootElement;
                    if(root.GetProperty("id").GetString()!=id)continue;
                    await Write(pipe,data,timeout.Token);
                    if(root.TryGetProperty("done",out _) || root.TryGetProperty("progress",out var info)&&info.GetString()=="No player found")break;
                }
            }
            catch(OperationCanceledException){}
            catch(IOException) when(!read.IsFaulted){}
        }
    }
    public static async Task<JsonElement?> Query(Action<string> status,CancellationToken ct)
    {
        using var pipe=new NamedPipeClientStream(".",Pipe,PipeDirection.In,PipeOptions.Asynchronous|PipeOptions.CurrentUserOnly);
        try {await pipe.ConnectAsync(2500,ct);}
        catch(TimeoutException){throw new Exception("Enable Answer Bar Audio in Chrome and reload the extension.");}
        while(true)
        {
            var msg=JsonSerializer.Deserialize<JsonElement>(await Read(pipe,ct));
            if(msg.TryGetProperty("error",out var error)){
                if(error.GetString()=="Highlight the listening question and choices, then retry.")return null;
                throw new Exception(error.GetString());
            }
            if(!msg.TryGetProperty("progress",out var progress))return msg;
            if(progress.GetString()=="No player found")return null;
            status(msg.GetProperty("detail").GetString()!);
        }
    }
}
