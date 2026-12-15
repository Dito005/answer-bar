namespace AnswerBar;
static class Checks
{
    static async Task BridgeTest(){
        using var child=System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Environment.ProcessPath!,Bridge.Origin){
            UseShellExecute=false,RedirectStandardInput=true,RedirectStandardOutput=true,CreateNoWindow=true
        })!;
        try{
            using var cts=new CancellationTokenSource(18000);
            var ct=cts.Token;
            for(int i=0;i<2;i++){
                var query=Bridge.Query(_=>{},ct);
                var msg=await Bridge.Read(child.StandardOutput.BaseStream,ct);
                var id=System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(msg).GetProperty("id").GetString();
                object reply=i==0?new{id,progress="No player found"}:new{id,done=true,question="test",audio=new[]{new{data=new string('x',100000)}}};
                await Bridge.Write(child.StandardInput.BaseStream,System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(reply),ct);
                var result=await query;
                if((i==0)!=(result==null))throw new Exception("Incorrect routing");
            }
        }finally{if(!child.HasExited)child.Kill();}
    }
    public static int Run(){
        try{
            void Check(bool b,string name){if(!b)throw new Exception(name);}
            Check(Bridge.Origin=="chrome-extension://jlcaalciidhgmgicakcombmakbjmpnmp/","extension identity");
            Check(Bridge.Resource("Practice").Contains("Matching"),"quiz");
            Check(Fingerprint.Count>15,"audio references");
            foreach(string mark in new[]{"on","off","A","B","C","D","E","F","✓","error"}){
                using var icon=Tray.Draw(mark);using var image=icon.ToBitmap();
                Check(Enumerable.Range(0,image.Width*image.Height).Any(i=>image.GetPixel(i%image.Width,i/image.Width).A>0),"tray icon");
            }
            var events=new List<string>();
            using var monitor=new KeysMonitor(events.Add,false);
            void Tap(params int[] keys){
                foreach(var k in keys)monitor.Key(k,true,0);
                foreach(var k in keys.Reverse())monitor.Key(k,false,120);
            }
            Tap(162,164,91);Tap(160);Tap(161,65);Tap(164,91);Tap(91,162,86);
            Check(string.Join(",",events)=="toggle,shift,screen,clipboard","shortcut states");
            Check(Engine.Parse("""{"items":[{"letter":"F","answer":"Six"}]}""").Display=="F","F");
            Check(Engine.Parse("""{"answer":"Water"}""").Display=="✓","written");
            Check(Engine.Parse("""{"optionCount":5,"selectedLetters":["C","E","A"]}""").Value=="A, C, E","multi");
            Check(Engine.Parse("""{"rowCount":2,"matches":[{"row":2,"letter":"A","prompt":"y","choice":"a"},{"row":1,"letter":"B","prompt":"x","choice":"b"}]}""").Value.StartsWith("1–B"),"pairs");
            using var buf=new MemoryStream();Bridge.Write(buf,[1,2,3],default).GetAwaiter().GetResult();buf.Position=0;
            Check(Bridge.Read(buf,default).GetAwaiter().GetResult().Length==3,"framing");
            Task.Run(BridgeTest).GetAwaiter().GetResult();
            File.WriteAllText("checks.txt","PASS · icons, shortcut states, answers, matching, bridge framing, Chrome identity, audio index and practice quiz");
            return 0;
        }catch(Exception e){File.WriteAllText("checks.txt",e.ToString());return 1;}
    }
}
