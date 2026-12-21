// Trusted page. Source enters a disposable worker as a Blob, never the document.
"use strict";
const canvas = document.querySelector("canvas"), ctx = canvas.getContext("2d");
let picking=false;
let worker, pending, timer, state, start, busy=false, dead=false;
function shutdown(){
    dead=true;document.title="stopped";
    clearTimeout(timer);
    if(worker)worker.terminate();
    if(pending)pending(false);
    pending=null;
}
function startScene(library, runtime, program){
    const url=URL.createObjectURL(new Blob([library,"\n;",runtime,"\n;",program,"\n"],{type:"text/javascript"}));
    worker=new Worker(url);
    URL.revokeObjectURL(url);
    worker.onerror=shutdown;
    worker.onmessage=({data})=>{
        if((data==="joint" || data==="stages" || data==="visibility") && pending && !picking){
            clearTimeout(timer);
            const done=pending;pending=null;done(data);return;
        }
        if(picking && pending && Number.isInteger(data) && data>=-1 && data<4){
            clearTimeout(timer);
            const done=pending;pending=null;done(data);return;
        }
        if(!pending || !(data instanceof ArrayBuffer) || data.byteLength!==960*480*4)return shutdown();
        clearTimeout(timer);
        const image=new ImageData(new Uint8ClampedArray(data),960,480);
        ctx.putImageData(image,0,0);
        const done=pending;pending=null;done(true);
    };
}
function frame(t,u,limit=1200,focus=state?.label ?? "",angle=0,options=state?.interaction ?? {}){
    if(dead || pending || !worker)return Promise.resolve(false);
    return new Promise(resolve=>{
        picking=!!options.hit;
        pending=resolve;
        timer=setTimeout(shutdown,limit);
        if(options.duration && options.progress==null){
        options={...options,progress:(options.elapsed+(performance.now()-start)/1000)/options.duration};
    }
    worker.postMessage([t,u,focus,angle,options]);
    });
}
// Compare raw pixels before JPEG compression. Ignore tiny flicker and codec noise.
function changed(a,b){
    let count=0;
    for(let i=0;i<a.length;i+=4){
        if(Math.abs(a[i]-b[i])+Math.abs(a[i+1]-b[i+1])+Math.abs(a[i+2]-b[i+2])>36)count++;
    }
    return count;
}
async function probe(labels=[],review=false,extras=0,preview=false,model=[]){
    const samples=[],pixels=[];
    for(const [t,u] of [[0,.35],[1.37,.35],[0,1],[1.37,1]]){
        const result=await frame(t,u,4500,labels,0,{audit:true,bare:preview,result:model[u===1?1:0]});
        if(typeof result==="string")return [result];
        if(!result)return null;
        const data=ctx.getImageData(0,0,960,480).data;
        let visible=0;
        for(let i=0;i<data.length;i+=4){
            if(Math.abs(data[i]-data[0])+Math.abs(data[i+1]-data[1])+Math.abs(data[i+2]-data[2])>36)visible++;
        }
        if(visible<2304)return ["visibility"];
        if(preview)return [canvas.toDataURL("image/jpeg",.8).split(",")[1]];
        pixels.push(data);
        samples.push(canvas.toDataURL("image/jpeg",.8).split(",")[1]);
    }
    if(changed(pixels[0],pixels[1])<96)return ["motion"];
    if(Math.max(changed(pixels[0],pixels[2]),changed(pixels[1],pixels[3]))<96)return ["slider"];
    // Hold time and inputs fixed. Reject a model whose reported output
    // has no visible consequence, even if the raw sliders move decoration.
    if(model.length){
        let effect=0;
        for(const j of [0,1]){
            const result=await frame(j*1.37,.35,4500,labels,0,{audit:true,result:0});
            if(typeof result==="string")return [result];
            if(!result)return null;
            effect=Math.max(effect,changed(pixels[j],ctx.getImageData(0,0,960,480).data));
        }
        if(effect<96)return ["slider"];
    }
    // Compare solo geometry to the same scene with that assembly removed.
    // Exclude label pixels and the background, even for textured skies.
    for(let solo=0;solo<labels.length;solo++){
        const opts={names:labels,solo,bare:true,result:model[0]};
        if(!await frame(0,.35,4500,"",0,opts))return null;
        const part=ctx.getImageData(0,0,960,480).data;
        if(!await frame(0,.35,4500,"",0,{...opts,hidden:[solo]}))return null;
        if(changed(part,ctx.getImageData(0,0,960,480).data)<32)return ["assembly"];
    }
    for(let i=0;i<extras;i++){
        const values=[.5,.5];values[i]=1;
        let effect=0;
        for(const j of [0,1]){
            const result=await frame(j*1.37,.35,4500,labels,0,{values,audit:true,result:model[i+2]});
            if(typeof result==="string")return [result];
            if(!result)return null;
            effect=Math.max(effect,changed(pixels[j],ctx.getImageData(0,0,960,480).data));
        }
        if(effect<96)return ["slider"];
    }
    if(review){
        for(const [t,u,angle,pitch] of [[.7,.35,-.48,0],[.7,.35,.48,0],[.7,.35,0,-.55],[3.14,.35,0,0],[1.37,0,0,0]]){
            const result=await frame(t,u,4500,"",angle,{pitch,audit:true,result:model[u===0?4:0]});
            if(typeof result==="string")return [result];
            if(!result)return null;
            samples.push(canvas.toDataURL("image/jpeg",.8).split(",")[1]);
        }
    }
    // A rewind must reproduce the opening pose, including after other slider
    // values. Reject accumulated transforms, new halo layers and random drift.
    const reset=await frame(0,.35,4500,labels,0,{audit:true,result:model[0]});
    if(typeof reset==="string")return [reset];
    if(!reset)return null;
    if(changed(pixels[0],ctx.getImageData(0,0,960,480).data)>=96)return ["rewind"];
    return samples;
}
function configure(input){
    state=input;start=performance.now();dirty=true;
    return !dead;
}
let dirty=false, last=0, saving=false, lastFrame=false;
async function tick(now){
    if(dead)return;
    requestAnimationFrame(tick);
    if(!state || busy || saving || (!state.rate&&!dirty&&!state.interaction?.duration) || now-last<40)return;
    dirty=false;busy=true;last=now;
    await frame(state.time+(now-start)*state.rate/1000,state.spread/100,lastFrame ? 1200 : 4500);
    lastFrame=true;
    busy=false;
}
// Only accept a bounded stage index in reply to an explicit click.
async function pick(x,y){
    if(!state||dead||saving)return -1;
    saving=true;
    try{
        while(busy&&!dead)await new Promise(r=>setTimeout(r,10));
        const t=state.time+(performance.now()-start)*state.rate/1000;
        const result=await frame(t,state.spread/100,1200,state.label,0,{...state.interaction,hit:[x,y]});
        return Number.isInteger(result)?result:-1;
    }finally{saving=false;dirty=true}
}
async function capture(t,progress=-1){
    if(!state||dead||saving)return null;
    saving=true;
    try {
        while(busy&&!dead)await new Promise(r=>setTimeout(r,10));
        const options=progress>=0 ? {...state.interaction,progress} : state.interaction;
        if(!await frame(t,state.spread/100,1200,state.label,0,options))return null;
        return canvas.toDataURL().split(",")[1];
    } finally { saving=false;dirty=true }
}
addEventListener("pagehide",shutdown);
requestAnimationFrame(tick);
