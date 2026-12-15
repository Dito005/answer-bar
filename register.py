import hashlib,base64,json,shutil
from pathlib import Path
home=Path.home()/'Library/Application Support'
root=home/'AnswerBar/Audio'
root.mkdir(mode=0o700,parents=True,exist_ok=True)
shutil.copy2('bridge.py',root/'bridge.py')
shutil.copytree('Chrome',root/'Chrome',dirs_exist_ok=True)
public = Path('extension-public.pem').read_text().splitlines()
assert public[0] == '-----BEGIN PUBLIC KEY-----' and public[-1] == '-----END PUBLIC KEY-----'
key = ''.join(public[1:-1])
manifest = root/'Chrome/manifest.json'
config = json.loads(manifest.read_text())
config['key'] = key
manifest.write_text(json.dumps(config, indent=2))
ext=hashlib.sha256(base64.b64decode(key)).hexdigest()[:32].translate(str.maketrans('0123456789abcdef','abcdefghijklmnop'))
name='com.adeel.answerbar.audio'
hosts=home/'Google/Chrome/NativeMessagingHosts'
hosts.mkdir(parents=True,exist_ok=True)
(hosts/(name+'.json')).write_text(json.dumps(dict(name=name,description='Answer Bar Audio',path=str(root/'bridge.py'),type='stdio',allowed_origins=['chrome-extension://'+ext+'/'])))
print(ext)
