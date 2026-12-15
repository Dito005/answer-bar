#!/usr/bin/python3
"""Chrome native messaging host and one-shot Answer Bar client."""
import json, os, select, socket, struct, sys, time
from pathlib import Path
os.umask(0o077)
root = Path.home()/'Library/Application Support/AnswerBar/Audio'
os.chdir(root)
address = 'chrome.sock'

def host():
    server = socket.socket(socket.AF_UNIX)
    try:
        server.bind(address)
    except OSError:
        with socket.socket(socket.AF_UNIX) as old:
            if old.connect_ex(address)==0:
                return
        os.unlink(address)
        server.bind(address)
    server.listen(3)
    source = sys.stdin.buffer
    def read_exact(n):
        buf=bytearray()
        while len(buf)<n:
            part=os.read(0,n-len(buf))
            if not part: sys.exit(0)
            buf.extend(part)
        return buf
    current = None
    while True:
        ready = select.select([0,server],[],[],1)[0]
        if current and time.monotonic()>deadline:
            current.close()
            current=None
        if server in ready:
            conn,_ = server.accept()
            conn.settimeout(2)
            kind=conn.recv(1)
            if kind!=b'?':
                conn.close()
            else:
                if current: current.close()
                current=conn
                deadline=time.monotonic()+50
                token=os.urandom(12).hex()
                msg=json.dumps(dict(id=token)).encode()
                sys.stdout.buffer.write(struct.pack('<I',len(msg))+msg)
                sys.stdout.buffer.flush()
        if 0 in ready:
            head=read_exact(4)
            if len(head)!=4: return
            n=struct.unpack('<I',head)[0]
            if n>16000000: return
            obj=json.loads(read_exact(n))
            if current and obj.get('id')==token:
                try: current.sendall(json.dumps(obj).encode()+b'\n')
                except OSError: obj['done']=True
                if obj.get('done'):
                    current.close()
                    current=None

def client():
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(52)
        s.connect(address)
        s.sendall(b'?')
        for line in s.makefile('rb'):
            sys.stdout.buffer.write(line)
            sys.stdout.flush()

if __name__=='__main__':
    if sys.argv[1:] == ['request']:
        try: client()
        except OSError: sys.exit(1)
    else: host()
