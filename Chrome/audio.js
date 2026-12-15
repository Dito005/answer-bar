function normalize(buffer){
  const rate=24000, count=Math.floor(Math.min(buffer.duration,90)*rate)
  if(count<rate/4)throw Error('Clip too short')
  const out=new OfflineAudioContext(1,count,rate), src=out.createBufferSource()
  src.buffer=buffer
  src.connect(out.destination)
  src.start()
  return out.startRendering().then(rendered=>{
    const samples=rendered.getChannelData(0), bytes=new Uint8Array(44+2*count), view=new DataView(bytes.buffer)
    const put=(i,s)=>bytes.set(new TextEncoder().encode(s),i)
    const word=(i,n)=>view.setUint32(i,n,true)
    put(0,'RIFF'); word(4,bytes.length-8); put(8,'WAVEfmt '); word(16,16); word(20,65537)
    word(24,rate);word(28,rate*2);word(32,16*65536+2);put(36,'data');word(40,count*2)
    let peak=0
    samples.forEach((v,i)=>{peak=Math.max(peak,Math.abs(v));view.setInt16(44+i*2,32767*Math.max(-1,Math.min(1,v)),true)})
    if(!(peak>0.0001))throw Error('Silent clip')
    let raw=''
    for(let i=0;i<bytes.length;i+=32768)raw+=String.fromCharCode(...bytes.subarray(i,i+32768))
    return {data:btoa(raw),duration:buffer.duration}
  })
}
async function sample(id){
  const stream=await navigator.mediaDevices.getUserMedia({audio:{mandatory:{chromeMediaSource:'tab',chromeMediaSourceId:id}},video:false})
  const ctx=new AudioContext()
  try{
    ctx.createMediaStreamSource(stream).connect(ctx.destination)
    const rec=new MediaRecorder(stream),parts=[]
    await new Promise((resolve,reject)=>{
      rec.ondataavailable=e=>parts.push(e.data)
      rec.onstop=resolve
      rec.onerror=reject
      rec.start()
      setTimeout(()=>rec.stop(),12000)
    })
    return await new Blob(parts).arrayBuffer()
  }finally{stream.getTracks().forEach(t=>t.stop());await ctx.close()}
}
async function decode(msg){
  const bytes=msg.stream?await sample(msg.stream):Uint8Array.from(atob(msg.data),c=>c.charCodeAt(0)).buffer
  const buffer=await new OfflineAudioContext(1,1,24000).decodeAudioData(bytes)
  return normalize(buffer)
}
chrome.runtime.onMessage.addListener((msg,_,respond)=>{
  if(msg.target!=='decoder')return
  decode(msg).then(respond,()=>respond(null))
  return true
})
