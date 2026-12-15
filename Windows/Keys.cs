using System.Runtime.InteropServices;
namespace AnswerBar;

sealed class KeysMonitor : IDisposable
{
    delegate IntPtr Hook(int n,IntPtr message,IntPtr data);
    [DllImport("user32.dll",SetLastError=true)] static extern IntPtr SetWindowsHookEx(int type,Hook proc,IntPtr module,uint thread);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h,int n,IntPtr msg,IntPtr data);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string? module);
    readonly Hook keyboard,mouse;
    readonly IntPtr kh,mh;
    readonly Action<string> send;
    readonly HashSet<int> held=new();
    bool blocked;
    string pending="";
    long start;
    public KeysMonitor(Action<string> dispatch,bool install=true){
        send=dispatch;
        keyboard=(n,m,d)=>{
            if(n>=0) Key(Marshal.ReadInt32(d),m==0x100||m==0x104,Environment.TickCount64);
            return CallNextHookEx(0,n,m,d);
        };
        mouse=(n,m,d)=>{
            if(n>=0&&m!=0x200&&held.Count>0)Cancel();
            return CallNextHookEx(0,n,m,d);
        };
        if(!install)return;
        kh=SetWindowsHookEx(13,keyboard,GetModuleHandle(null),0);
        mh=SetWindowsHookEx(14,mouse,GetModuleHandle(null),0);
        if(kh==0||mh==0){Dispose();throw new Exception("Could not register shortcuts.");}
    }
    void Cancel(){blocked=true;pending="";}
    static int Flag(int key)=>key switch{162 or 163=>1,164 or 165=>2,91 or 92=>4,160 or 161=>8,_=>0};
    int Mask=>held.Aggregate(0,(m,k)=>m|Flag(k));
    public void Key(int key,bool down,long now){
        if(Flag(key)==0){
            if(held.Count==0)return;
            if(down&&!blocked){
                var action=(Mask,key) switch{(5,65)=>"selection",(6,65)=>"note",(5,86)=>"clipboard",_=>""};
                if(action!="")pending=action;
                else Cancel();
            }
            return;
        }
        if(down){
            if(!held.Add(key))return;
            if(blocked)return;
            if(pending is "selection" or "note" or "clipboard"){Cancel();return;}
            pending=Mask switch{7=>"toggle",6=>"screen",8=>"shift",_=>""};
            if((Mask&8)!=0&&held.Count>1)Cancel();
            start=now;
        } else {
            if(!held.Remove(key)||held.Count>0)return;
            if(!blocked&&pending!=""&&(pending!="shift"||now-start<450)&&(pending!="screen"||now-start<1200))send(pending);
            blocked=false;pending="";
        }
    }
    public void Dispose(){if(kh!=0)UnhookWindowsHookEx(kh);if(mh!=0)UnhookWindowsHookEx(mh);}
}
