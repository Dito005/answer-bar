using System.Security.Cryptography;
using System.Text.RegularExpressions;
namespace AnswerBar;
static class Fingerprint
{
    static readonly Dictionary<string,string> library = new();
    static readonly Dictionary<ulong,(int id,int position)> landmarks = new();
    static readonly string[] keys;
    static readonly int[] lengths;
    static Fingerprint(){
        var s=Bridge.Resource("index");
        foreach(Match m in Regex.Matches(s,"\"([0-9a-f]{64})\": \"(.*?)\"[,]?\\r?$",RegexOptions.Multiline))
            library[m.Groups[1].Value]=m.Groups[2].Value;
        string Line(string k)=>s.Split('\n').First(x=>x.Contains("let "+k+" = ["));
        keys=Regex.Matches(Line("keys"),"[0-9a-f]{64}").Select(m=>m.Value).ToArray();
        lengths=Regex.Matches(Line("lengths"),@"\d+").Select(m=>int.Parse(m.Value)).ToArray();
        foreach(Match m in Regex.Matches(s,@"^ +([a-f0-9]+) (\d+) (\d+)\r?$",RegexOptions.Multiline))
            landmarks[Convert.ToUInt64(m.Groups[1].Value,16)]=(int.Parse(m.Groups[2].Value),int.Parse(m.Groups[3].Value));
    }
    public static int Count=>library.Count;
    public static string? Lookup(byte[] bytes){
        var key=Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
        if(library.TryGetValue(key,out var hit))return hit;
        int count=(bytes.Length-44)/2;
        if(count<72000)return null;
        ulong hash=0,power=1;
        for(int i=0;i<1024;i++)power*=257;
        var votes=new Dictionary<(int,int),int>();
        for(int n=0;n<count;n++){
            hash=hash*257+BitConverter.ToUInt16(bytes,44+n*2);
            if(n>=1024)hash-=BitConverter.ToUInt16(bytes,44+(n-1024)*2)*power;
            if(n<1023||!landmarks.TryGetValue(hash,out var point))continue;
            int offset=point.position-(n-1023);
            if(offset<0||offset+count>lengths[point.id])continue;
            var vote=(point.id,offset);
            if((votes[vote]=votes.GetValueOrDefault(vote)+1)>=Math.Max(5,count/12000-1))return library.GetValueOrDefault(keys[point.id]);
        }
        return null;
    }
}
