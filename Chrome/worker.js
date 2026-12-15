importScripts('scan.js')
let port,pending,active
const cache=new Map()
function connect(){
  if(port)return
  port=chrome.runtime.connectNative('com.adeel.answerbar.audio')
  port.onDisconnect.addListener(()=>{void chrome.runtime.lastError;port=null;pending=active=null})
  port.onMessage.addListener(({id})=>{
    active=id;pending=null
    run(id).catch(()=>send(id,{error:'Cannot access this tab. Check Chrome site access and try again.',done:true}))
  })
}
function send(id,payload){
  if(id!==active||!port)return
  port.postMessage({id,...payload})
  if(payload.done){active=null;pending=null}
}
chrome.alarms.onAlarm.addListener(connect)
chrome.alarms.create('reconnect',{periodInMinutes:1})
connect()

async function decoder(){
  if(!await chrome.offscreen.hasDocument())await chrome.offscreen.createDocument({
    url:'offscreen.html',reasons:['USER_MEDIA','BLOBS'],justification:'Decode question clips or sample a tab after a toolbar click'
  })
}
async function getClip(tabId,documentId,url){
  const key=documentId+url
  const hit=cache.get(key)
  if(hit&&hit.until>Date.now())return hit.clip
  const [result]=await chrome.scripting.executeScript({target:{tabId,documentIds:[documentId]},func:readMedia,args:[url]})
  if(!result?.result)return
  const clip=await chrome.runtime.sendMessage({target:'decoder',data:result.result})
  if(!clip)return
  clip.format=url.match(/\.(mp3|wav|ogg|oga|m4a|aac|webm)(?:[?#]|$)/i)?.[1].toUpperCase()||'Audio'
  if(cache.size>=5)cache.delete(cache.keys().next().value)
  cache.set(key,{clip,until:Date.now()+90000})
  setTimeout(()=>{if(cache.get(key)?.clip===clip)cache.delete(key)},91000)
  return clip
}
async function run(id){
  const fail=error=>send(id,{error,done:true})
  const [tab]=await chrome.tabs.query({active:true,lastFocusedWindow:true})
  if(!tab||!/^https?:/.test(tab.url)||tab.incognito)return fail('Open a regular Chrome webpage.')
  const tabId=tab.id
  const frames=await chrome.scripting.executeScript({target:{tabId,allFrames:true},func:scan})
  const candidates=frames.filter(x=>x.result?.clips.length).sort((a,b)=>b.result.score-a.result.score)
  if(candidates.length>1 && candidates[0].result.score<7)return fail('Several players detected. Point at the intended player and retry.')
  const chosen=candidates[0]||frames.find(x=>x.result?.question)
  if(!chosen)return fail('Highlight the listening question and choices, then retry.')
  const {clips,ambiguous}=chosen.result
  const question=chosen.result.question||frames.find(f=>f.frameId===0)?.result?.question
  if(!question)return fail('Highlight the listening question and choices, then retry.')
  if(ambiguous||clips.length>3)return fail('Multiple sources. Highlight one question and try again.')
  if(clips.some(c=>c.protected||c.urls.some(u=>/\.(m3u8|mpd)(?:[?#]|$)/i.test(u))))return fail('Protected media or unsupported stream. No audio sent.')
  if(active!==id)return
  await decoder()
  const audio=[]
  for(const c of clips){
    let clip
    for(const url of c.urls.slice(0,3)){
      if(active!==id)return
      clip=await getClip(tabId,chosen.documentId,url).catch(()=>null)
      if(clip)break
    }
    if(!clip)break
    audio.push(clip)
  }
  const current=await chrome.tabs.get(tabId)
  if(current.url!==tab.url||!current.active||active!==id)return fail('Tab changed. Try again.')
  if(audio.length && audio.length===clips.length){
    return send(id,{question,audio,done:true})
  }
  if(clips.length>1)return fail('Some clips unavailable. No answer requested.')
  pending={tabId,url:tab.url,id,question,documentId:chosen.documentId}
  const reason=!clips.length?'No player found':!clips[0].urls.length?'No audio URL':'Clip unreadable'
  send(id,{progress:reason,detail:'No direct audio. Hover over the question and retry. For permitted audio, play it and click Answer Bar Audio in Chrome within 20 seconds for a 12-second tab sample.'})
  setTimeout(()=>{if(pending?.id===id)fail('No accessible audio. Retry and click the extension while playing permitted audio.')},20000)
}
chrome.action.onClicked.addListener(async tab=>{
  const p=pending
  if(!p||p.tabId!==tab.id||p.url!==tab.url){
    await chrome.action.setBadgeText({text:'⌘⌥⌃'})
    setTimeout(()=>chrome.action.setBadgeText({text:''}),3000)
    return
  }
  pending=null
  try{
    const [check]=await chrome.scripting.executeScript({target:{tabId:tab.id,documentIds:[p.documentId]},func:()=>![...document.querySelectorAll('video,audio')].some(e=>e.mediaKeys||e.srcObject)})
    if(!check?.result||p.id!==active)throw Error()
    const stream=await chrome.tabCapture.getMediaStreamId({targetTabId:tab.id})
    send(p.id,{progress:'Listening…',detail:'Sampling 12 seconds of tab audio.'})
    const clip=await chrome.runtime.sendMessage({target:'decoder',stream})
    if(!clip||(await chrome.tabs.get(tab.id)).url!==p.url)throw Error()
    send(p.id,{question:p.question,audio:[{...clip,format:'Tab'}],done:true})
  }catch{send(p.id,{error:'Tab capture unavailable or silent. No answer requested.',done:true})}
})

