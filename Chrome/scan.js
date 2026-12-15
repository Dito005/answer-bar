async function scan() {
  const bright='.d2l-quiz-question-autosave-container'
  const selector=bright+',[id^=question_],.quiz_question,.question-block, .Question, .quizQuestion, [data-question-id], [data-question], .question, .que, .quiz-question, .question-container, [role="group"], fieldset, article, li.question'
  const media='audio,video'
  const audioLink = /\.(mp3|wav|ogg|oga|m4a|aac|webm|m3u8|mpd)(?:[?#]|$)/i
  const visible=e=>{
    const r=e.getBoundingClientRect()
    return r.bottom>0 && r.top<innerHeight && r.width && r.height && e.checkVisibility()
  }
  const selection=getSelection()
  const selected=selection.toString().trim().slice(0,4000)
  const resources=()=>performance.getEntriesByType('resource').filter(x=>
    ['audio','video'].includes(x.initiatorType)||audioLink.test(x.name)||x.contentType?.startsWith('audio/'))
  // Brightspace renders the prompt and each answer in separate open shadow roots.
  const blocks=root=>[...root.querySelectorAll('d2l-html-block')].map(b=>b.shadowRoot).filter(Boolean)
  const owner=e=>e.getRootNode().host||e
  const questionText=e=>{
    if(!e.matches(bright))return e.innerText.trim()
    const parts=blocks(e).map(r=>(r.querySelector('.d2l-html-block-rendered')||r.firstElementChild)?.innerText?.trim()).filter(Boolean)
    const normal=e.innerText.trim().replace(/\s+/g,' ')
    return [...parts,normal].filter(Boolean).join('\n')
  }
  const find=()=>[document,...blocks(document)].flatMap(root=>[...root.querySelectorAll(media+',a[href]')]).filter(e=>e.matches(media)||audioLink.test(e.href))
  if(!find().some(e=>e.href||e.currentSrc||e.src||e.querySelector('source[src]'))&&!resources().length)
    await new Promise(resolve=>{
      const done=()=>{observer.disconnect(); clearTimeout(timer); resolve()}
      const observer=new MutationObserver(()=>{if(find().some(e=>e.href||e.currentSrc||e.src||e.querySelector('source[src]')))done()})
      const timer=setTimeout(done,1800)
      for(const root of [document,...blocks(document)])observer.observe(root,{childList:true,subtree:true,attributes:true,attributeFilter:['src','href']})
    })
  const entries=find()
  function context(e){
    const container=owner(e).closest(bright)
    if(container)return container
    const explicit=e.closest(selector)
    if(explicit?.innerText.trim().length>8)return explicit
    for(let p=e.parentElement;p && p!==document.body;p=p.parentElement){
      if(p.innerText.trim().length>8 && (/[?？]/.test(p.innerText)||p.querySelector('input[type=radio],label,.answers,.choices')))return p
    }
    return explicit||e.closest('section,form,main')||e.parentElement
  }
  const questions=[...new Set([...entries.map(context),...document.querySelectorAll(selector)])]
    .filter(e=>e&&visible(e)&&questionText(e).length>4&&(!e.closest(bright)||e.matches(bright)))
  function score(e){
    const r=e.getBoundingClientRect()
    return (selected&&e.contains(selection.anchorNode)?100:0)+(e.matches(':hover')?8:0)+
      (e.contains(document.activeElement)&&document.activeElement!==document.body?4:0)+
      (entries.some(m=>e.contains(owner(m))||e.contains(m))?2:0)-Math.abs((r.top+r.bottom)/2-innerHeight/2)/innerHeight
  }
  const q=questions.sort((a,b)=>score(b)-score(a))[0]
  const relevant=q?entries.filter(e=>q.contains(e)||q.contains(owner(e))):entries
  if(!relevant.length&&entries.length===1&&questions.length<=1)relevant.push(entries[0])
  let question=q?questionText(q):selected
  if(q&&selected&& !q.contains(selection.anchorNode))question=selected
  if(q&&!q.matches(bright)&&question!==selected){
    const extra=[...q.querySelectorAll('input[type=radio],input[type=checkbox],button,select option')]
      .map(control=>control.getAttribute('aria-label')||control.innerText||control.labels?.[0]?.innerText)
      .filter(t=>t&&t.length<300&&!question.includes(t))
    if(extra.length)question+='\n'+extra.join('\n')
  }
  if(!question && entries.length<=1 && document.body.innerText.length<=3000 && /[?？]/.test(document.body.innerText))question=document.body.innerText.trim()
  if(!question||question.length>6000)question=selected
  const clips=relevant.map(e=>({
    protected:!!(e.mediaKeys||e.srcObject),
    urls:[...new Set([e.href,e.currentSrc,e.src,...[...e.querySelectorAll('source')].map(s=>s.src)].filter(u=>u&&/^(https?:|blob:|data:audio)/.test(u)&&u.length<8000000))]
  }))
  const network=[...new Set(resources().map(x=>x.name).filter(x=>/^https?:/.test(x)))]
  if(!clips.length&&entries.length===0&&network.length===1&&questions.length<=1)clips.push({urls:network})
  if(clips.length===1&&entries.length===1&&network.length===1&&
     (!clips[0].urls.length||clips[0].urls.every(u=>u.startsWith('blob:'))))clips[0].urls.push(...network)
  return {question,clips,score:q?score(q):selected?50:0,ambiguous:!clips.length&&network.length>1}
}

async function readMedia(url){
  try{
    const wav=/\.wav(?:[?#]|$)/i.test(url)
    const response=await fetch(url,{credentials:'same-origin',signal:AbortSignal.timeout(20000)})
    if(!response.ok||/mpegurl|dash\+xml|text\/html/i.test(response.headers.get('content-type')||'')||(!wav&&+response.headers.get('content-length')>24000000))return
    const reader=response.body.getReader()
    let size=0,parts=[]
    for(;;){
      const {value,done}=await reader.read()
      if(done)break
      if((size+=value.length)>24000000){
        await reader.cancel()
        if(!wav)return
        // Keep a bounded prefix of long, ordinary PCM WAVs. Reject unfamiliar encodings.
        const bytes=new Uint8Array(await new Blob([...parts,value]).slice(0,24000000).arrayBuffer())
        const v=new DataView(bytes.buffer)
        const tag=i=>String.fromCharCode(...bytes.subarray(i,i+4))
        if(tag(0)!=='RIFF'||tag(8)!=='WAVE')return
        let stride=0,rate=0,pos=12
        for(;pos<65536;){
          const n=v.getUint32(pos+4,true)
          if(tag(pos)==='fmt '&&n>=16&&v.getUint16(pos+8,true)===1){
            stride=v.getUint16(pos+20,true)
            rate=v.getUint32(pos+12,true)
          }
          if(tag(pos)==='data')break
          pos+=8+n+(n%2)
        }
        if(pos>=65536||!stride||!rate)return
        const len=Math.min(rate*91,Math.floor((bytes.length-pos-8)/stride),Math.floor(v.getUint32(pos+4,true)/stride))*stride
        if(len<stride)return
        v.setUint32(pos+4,len,true)
        v.setUint32(4,pos+len,true)
        parts=[bytes.subarray(0,pos+8+len)]
        break
      }
      parts.push(value)
    }
    return await new Promise(resolve=>{
      const r=new FileReader()
      r.onloadend=()=>resolve(r.result?.split(',')[1])
      r.readAsDataURL(new Blob(parts))
    })
  }catch{return null}
}
