"use strict";
const canvas = document.querySelector("canvas");
const renderer = new THREE.WebGLRenderer({antialias:true,preserveDrawingBuffer:true});
renderer.setSize(1440,720);
const ctx=canvas.getContext("2d"), world=new THREE.Scene(), camera=new THREE.OrthographicCamera(-4,4,2,-2,.01,50);
camera.position.z=12;
world.background=new THREE.Color(0x131e27);
world.add(new THREE.HemisphereLight(0xe9faff,0x67738a,1.6));
for(const [x,y,z,color] of [[2,4,3,0xfff2df],[-4,1,2,0xaeefff],[0,2,-4,0x72d9ff]]){
    const light=new THREE.DirectionalLight(color,2.4);
    light.position.set(x,y,z); world.add(light);
}
const root=new THREE.Group();
world.add(root);
root.rotation.order="YXZ";
root.rotation.set(.22,-.52,0);
let state, start, drag, down, last=0, selected=-1;
const groups=[];
function mesh(parent,geo,material,x=0,y=0,z=0){
    const object=new THREE.Mesh(geo,material);
    object.position.set(x,y,z);parent.add(object);return object;
}
function cylinder(parent,r,w,m){
    const item=mesh(parent,new THREE.CylinderGeometry(r,r,w,64),m);
    item.rotation.z=Math.PI/2;return item;
}
function metal(color){return new THREE.MeshStandardMaterial({color,metalness:.48,roughness:.34})}
const shaft=cylinder(root,.115,1,metal(0x9fb5c3));
const colors={steel:0xb9ccdc,graphite:0x52667a,copper:0xf7a062,teal:0x47dbc5};
function build(p){
    const g=new THREE.Group(),r=p.radius,n=p.count||12,m=metal(colors[p.finish]||colors.steel);
    root.add(g);groups.push({g,m,p});
    if(p.shape==="ring"){
        mesh(g,new THREE.TorusGeometry(r,.075,16,80),m).rotation.y=Math.PI/2;
        return;
    }
    cylinder(g,p.shape==="rotor"?r*.28:p.shape==="gear"?r*.85:r,.24,m);
    cylinder(g,.195,.31,m);
    if(p.shape==="rotor"||p.shape==="gear"){
        const blade=p.shape==="rotor";
        const geometry=new THREE.BoxGeometry(blade?.09:.21,r*(blade?.74:.19),r*2.9/n);
        for(let i=0;i<n;i++){
            const arm=new THREE.Group();
            g.add(arm);arm.rotation.x=i*Math.PI*2/n;
            const b=mesh(arm,geometry,m,0,r*(blade?.62:.91));
            if(blade){b.rotation.y=.58;b.rotation.x=.21}
        }
    }
    for(let i=0;i<6;i++){
        const bolt=cylinder(g,.024,.34,metal(0x243440));
        bolt.position.y=.155*Math.cos(i*Math.PI/3);
        bolt.position.z=.155*Math.sin(i*Math.PI/3);
    }
}
function renderAt(seconds){
    const span=(groups.length-1)*.36;
    const width=span+(5.5-span)*state.spread/100;
    shaft.scale.y=width+1.12;
    const active=selected>=0?selected:state.focus;
    groups.forEach(({g,m,p},i)=>{
        g.position.x=width*(i/(groups.length-1)-.5);
        if(p.shape!=="ring")g.rotation.x=seconds*Math.PI/3;
        m.emissive.setHex(i===active?0x157562:0);
    });
    renderer.render(world,camera);
    ctx.drawImage(renderer.domElement,0,0);
    ctx.textAlign="center";ctx.font="500 31px system-ui";ctx.fillStyle="#dbeaf4";
    ctx.fillText(active>=0?groups[active].p.label:"Drag to rotate   ·   Click a part",720,685);
}
function seconds(){return state.time+(performance.now()-start)*state.rate/1000}
function configure(data){
    if(!state)data.parts.forEach(build);
    if(state && state.focus!==data.focus)selected=-1;
    state=data;start=performance.now();renderAt(seconds());return true;
}
function capture(t){
    if(!state || renderer.getContext().isContextLost())return null;
    renderAt(t);const result=canvas.toDataURL();renderAt(seconds());return result.split(",")[1];
}
function tick(t){
    if(state && state.rate && t-last>=32){renderAt(seconds());last=t}
    requestAnimationFrame(tick);
}
canvas.onpointerdown=e=>{down=drag=e;canvas.setPointerCapture(e.pointerId)};
canvas.onpointermove=e=>{
    if(!drag||!state)return;
    root.rotation.y+=(e.clientX-drag.clientX)*.011;
    root.rotation.x=Math.min(1.4,Math.max(-1.4,root.rotation.x+(e.clientY-drag.clientY)*.01));
    drag=e;renderAt(seconds());
};
canvas.onpointerup=e=>{
    if(!down || !state || Math.hypot(e.clientX-down.clientX,e.clientY-down.clientY)>4)return;
    const ray=new THREE.Raycaster();
    ray.setFromCamera({x:2*e.clientX/innerWidth-1,y:1-2*e.clientY/innerHeight},camera);
    let node=ray.intersectObjects(groups.map(item=>item.g),true)[0]?.object;
    while(node && node.parent!==root)node=node.parent;
    const hit=groups.findIndex(item=>item.g===node);
    selected=selected===hit?-1:hit;
    renderAt(seconds());
};
canvas.onlostpointercapture=()=>{drag=null};
requestAnimationFrame(tick);
