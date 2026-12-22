// Dedicated worker. Its inherited CSP denies connections and external scripts.
"use strict";
(()=>{
    const send=self.postMessage.bind(self);
    for(const name of ["Worker","SharedWorker","BroadcastChannel","WebSocket","WebTransport","RTCPeerConnection","fetch","XMLHttpRequest","importScripts","EventSource","indexedDB","caches","postMessage"]){
        Object.defineProperty(self,name,{value:undefined,configurable:false,writable:false});
    }
    // A continuous foreground run at an edge often means the camera cut off a part.
    // Choose framing once so rotating parts do not make the camera pulse.
    function touchesEdge(bytes) {
        const edge=(start,step,n)=>{
            let run=0;
            for(let k=0;k<n;k++){
                const p=start+k*step;
                const contrast=Math.abs(bytes[p]-bytes[0])+Math.abs(bytes[p+1]-bytes[1])+Math.abs(bytes[p+2]-bytes[2]);
                run=contrast>72?run+1:0;
                if(run>=10)return true;
            }
            return false;
        };
        return edge(0,4,960)||edge(479*3840,4,960)||edge(0,3840,480)||edge(959*4,3840,480);
    }
    function studio(scene) {
        // Softboxes reflected by rough metals. Build once, entirely inside the worker.
        if(!scene.environment){
            // Linear radiance, with narrow strip lights for machined edges and
            // a broad, feathered overhead source for satin and rough surfaces.
            const w=256,h=128,texels=new Uint16Array(w*h*4);
            const half=THREE.DataUtils.toHalfFloat;
            for(let y=0;y<h;y++)for(let x=0;x<w;x++){
                const u=x/w,v=y/h,i=4*(y*w+x);
                const panel=(cx,cy,rx,ry)=>1/(1+((u-cx)/rx)**8+((v-cy)/ry)**8);
                const key=1.25*panel(.29,.71,.11,.12);
                const rim=1.85*panel(.66,.57,.019,.21)+1.05*panel(.92,.63,.036,.16);
                const soft=.035+.12*v+.22*panel(.5,.9,.48,.08);
                texels.set([half(soft*.84+key+rim*.59),half(soft+key*.9+rim*.82),
                    half(soft*1.22+key*.74+rim),half(1)],i);
            }
            const texture=new THREE.DataTexture(texels,w,h,THREE.RGBAFormat,THREE.HalfFloatType);
            texture.mapping=THREE.EquirectangularReflectionMapping;
            texture.needsUpdate=true;
            scene.environment=texture;
        }
        scene.background??=new THREE.Color(0x101b2b);
        // Leave emissive changes and unlit graphics in the original color pipeline.
        scene.add(new THREE.HemisphereLight(0xe1edff,0x92849a,1.02));
        for(const [x,y,z,color,power] of [[-4,6,5,0xffecd7,2.65],[5,1,3,0xa8cdff,1.45],[2,4,-5,0x99ddff,3.2]]){
            const light=new THREE.DirectionalLight(color,power);
            light.position.set(x,y,z);
            scene.add(light);
        }
    }

    // Ignore isolated stars and faint backdrop noise. Fit once to avoid camera pumping.
    function framing(bytes, annotated) {
        if(touchesEdge(bytes))return annotated ? .74 : .82;
        let xs=new Uint32Array(960),ys=new Uint32Array(480),n=0;
        for(let y=0;y<480;y+=2)for(let x=0;x<960;x+=2){
            const p=(y*960+x)*4;
            const delta=Math.abs(bytes[p]-bytes[0])+Math.abs(bytes[p+1]-bytes[1])+Math.abs(bytes[p+2]-bytes[2]);
            if(delta>105){xs[x]++;ys[y]++;n++}
        }
        if(n<80)return 1;
        function radius(bins){
            let left=0,right=bins.length-1,a=0,b=0;
            while(a+bins[left]<n*.005)a+=bins[left++];
            while(b+bins[right]<n*.005)b+=bins[right--];
            return Math.max(1-2*left/bins.length,2*right/bins.length-1);
        }
        const lens=()=>Math.min(1.95, .89/radius(xs), (annotated ? .73 : .86)/radius(ys));
        const inclusive=lens();
        if(!annotated || inclusive>=1.4)return inclusive;
        // Star fields can occupy the whole viewport even when the labeled subject
        // is tiny. Use the dense silhouette only when most of the detail survives.
        // Bound any zoom relative to the full frame to protect thin appendages.
        const trim=bins=>{
            let total=0;
            for(let i=0;i<bins.length;i++){
                if(bins[i]<3)bins[i]=0;
                total+=bins[i];
            }
            return total;
        };
        const nx=trim(xs),ny=trim(ys);
        if(Math.min(nx,ny)<n*.85)return inclusive;
        n=Math.min(nx,ny);
        return Math.min(inclusive*1.35,lens());
    }

    // A pick returns only a stage index. No scene objects or generated strings leave the worker.
    const targets=[],railOrder=[];
    function stage(node,names){
        for(let n=node;n && n!==scene;n=n.parent){
            const i=names.indexOf(n.userData?.part ?? n.userData?.label);
            if(i>=0)return i;
        }
        return -1;
    }
    // Two markers in different local frames must agree in world space before viewer transforms.
    let initialJoints;
    const pinMounts=new Map();
    function connected(nodes){
        const pairs=new Map();
        for(const node of nodes){
            const key=node.userData?.joint;
            if(key===undefined)continue;
            if(typeof key!=="string" || !key.length || key.length>48)return false;
            // A moving marker could conceal a detached linkage by following the other body.
            if(initialJoints===undefined)pinMounts.set(node,{parent:node.parent,local:node.position.clone()});
            const mount=pinMounts.get(node);
            if(!mount || node.parent!==mount.parent || !(node.position.distanceTo(mount.local)<1e-6))return false;
            if(!pairs.has(key))pairs.set(key,[]);
            pairs.get(key).push(node);
        }
        initialJoints??=Array.from(pairs.keys());
        if(initialJoints.length!==pairs.size || initialJoints.some(key=>!pairs.has(key)))return false;
        for(const pair of pairs.values()){
            if(pair.length!==2 || pair[0].parent===pair[1].parent)return false;
            const a=pair[0].getWorldPosition(new THREE.Vector3());
            const b=pair[1].getWorldPosition(new THREE.Vector3());
            if(!(a.distanceTo(b)<=camera.position.distanceTo(a)*.001))return false;
        }
        return true;
    }
    function pick(hit,names,meshes){
        const [x,y]=hit;
        for(const box of targets){
            if(Math.abs(x*960-box.x)<box.width/2+5 && Math.abs(y*480-box.y)<23)return names.indexOf(box.text);
        }
        const ray=new THREE.Raycaster();
        ray.setFromCamera(new THREE.Vector2(2*x-1,1-2*y),camera);
        const first=ray.intersectObjects(meshes,false)[0];
        return first ? stage(first.object,names) : -1;
    }
    // A mesh may share its original material with unedited siblings. Never mutate that material.
    const copies=new WeakMap();
    function styled(source,index,edit,dim){
        let entries=copies.get(source);
        if(!entries){entries=new Map();copies.set(source,entries)}
        let material=entries.get(index);
        if(!material){material=source.clone();entries.set(index,material)}
        else material.copy(source);
        if(edit.color!=null)material.color?.setHex(edit.color);
        if(dim)material.color?.multiplyScalar(1-.64*dim);
        if(edit.opacity<1){
            material.transparent=true;
            material.opacity=source.opacity*edit.opacity;
            material.depthWrite=false;
        }
        return material;
    }
    // Sample part-local transforms separately, then run the ordinary update last for the camera,
    // lighting, controls and all other meshes. The worker accepts at most four named parts.
    function retime(time,value,options){
        const poses=[];
        if(options.stalled || !options.edits)return poses;
        const names=options.names;
        options.edits.forEach((edit,i)=>{
            if(edit.rate==null || (edit.rate===1 && !edit.offset))return;
            update(time*edit.rate+edit.offset,value,options.values??[.5,.5],options.result);
            scene.traverse(node=>{
                if(stage(node,names)===i)poses.push([node,node.position.clone(),node.quaternion.clone(),node.scale.clone()]);
            });
        });
        return poses;
    }
    // Apply user transforms only for this sample, after the animation update.
    function arrange(nodes,anchors,names,options,poses,emphasis){
        const undo=[];
        for(const [node,p,q,s] of poses){
            const pos=node.position.clone(),rot=node.quaternion.clone(),scale0=node.scale.clone();
            node.position.copy(p);node.quaternion.copy(q);node.scale.copy(s);
            undo.push(()=>{node.position.copy(pos);node.quaternion.copy(rot);node.scale.copy(scale0)});
        }
        const centers=names.map(name=>anchors.find(a=>a.userData.label===name)?.getWorldPosition(new THREE.Vector3()));
        const mean=new THREE.Vector3();
        for(const p of centers)if(p)mean.add(p);
        mean.divideScalar(centers.filter(Boolean).length||1);
        const offsets=centers.map(p=>p?.sub(mean).multiplyScalar(.65));
        // Concentric groups have no useful radial separation. Fan them along the film plane.
        if(options.explode && offsets.length>1){
            const span=camera.position.distanceTo(mean)*Math.tan(camera.fov*Math.PI/360)/(scale*camera.zoom);
            const right=new THREE.Vector3(1,0,0).applyQuaternion(camera.quaternion);
            const projected=offsets.map(p=>p?.dot(right)??0);
            if(Math.max(...projected)-Math.min(...projected)<span*.4){
                offsets.forEach((_,i)=>{offsets[i]=right.clone().multiplyScalar(span*2.8*(i/(offsets.length-1)-.5))});
            }
        }
        for(const node of nodes){
            const i=stage(node,names);
            const dim=i>=0 && i!==options.center ? emphasis : 0;
            const edit=options.edits?.[i]??{};
            if(node.geometry && node.material && (dim || edit.color!=null || (edit.opacity>0 && edit.opacity<1))){
                const source=node.material;
                node.material=Array.isArray(source)?source.map(m=>styled(m,i,edit,dim)):styled(source,i,edit,dim);
                undo.push(()=>{node.material=source});
            }
            if(node.geometry && (edit?.opacity===0 || options.hidden?.includes(i) || (options.solo>=0 && options.solo!==i))){
                if(node.visible){node.visible=false;undo.push(()=>{node.visible=true})}
            }
            if(options.explode && offsets[i] && stage(node.parent,names)!==i){
                const prior=node.position.clone();
                const world=node.getWorldPosition(new THREE.Vector3()).add(offsets[i]);
                node.position.copy(node.parent.worldToLocal(world));
                undo.push(()=>node.position.copy(prior));
            }
        }
        return ()=>{for(let i=undo.length-1;i>=0;i--)undo[i]()};
    }
    let overlay;
    // Keep detached callouts on their own assembly as it translates. Preserve the authored
    // target inside the bounds, and avoid chasing individual blades on a rotating group.
    function projectParts(anchors,camera,lesson){
        const names=anchors.map(a=>a.userData.label);
        const bounds=anchors.map(()=>new THREE.Box3());
        const surfaces=anchors.map(()=>[]);
        const clusters=lesson ? anchors.map(a=>({
            anchor:a.getWorldPosition(new THREE.Vector3()),sum:new THREE.Vector3(),count:0,gap:Infinity
        })) : null;
        scene.traverseVisible(node=>{
            if(!node.isMesh || node.isInstancedMesh || node.isSkinnedMesh)return;
            const index=stage(node,names);
            if(index<0)return;
            const geometry=node.geometry;
            if(surfaces[index].length<8)surfaces[index].push(node);
            if(!geometry.boundingBox)geometry.computeBoundingBox();
            const meshBox=geometry.boundingBox.clone().applyMatrix4(node.matrixWorld);
            bounds[index].union(meshBox);
            if(clusters && !meshBox.isEmpty()){
                const group=clusters[index];
                group.gap=Math.min(group.gap,meshBox.distanceToPoint(group.anchor));
                group.sum.add(meshBox.getCenter(new THREE.Vector3()));
                group.count++;
            }
        });
        const projected=anchors.map((anchor,i)=>{
            const p=anchor.getWorldPosition(new THREE.Vector3()), box=bounds[i];
            // An anchor between a nose cone and a ring of blades can be inside
            // the overall box but in empty air. Use the cluster, never a spinning tip.
            const group=clusters?.[i];
            if(group?.count>=3 && group.gap>.06*box.getSize(new THREE.Vector3()).length()){
                p.copy(group.sum).divideScalar(group.count);
            }else if(!box.isEmpty() && !box.containsPoint(p))box.getCenter(p);
            return p.project(camera);
        });
        // Coaxial parts often share one pivot. Spread coincident leaders onto actual
        // surface vertices. Limit work to 8 meshes x 96 samples per stage.
        return projected.map((p,i)=>{
            if(!projected.some((q,j)=>i!==j && Math.hypot(480*(p.x-q.x),240*(p.y-q.y))<12))return p;
            const dx=i<2 && anchors.length>2 ? -1 : 1, dy=i%2===0 ? 1 : -1;
            let best=0, target=p;
            const v=new THREE.Vector3();
            for(const mesh of surfaces[i]){
                const attr=mesh.geometry.attributes.position;
                if(!attr)continue;
                for(let k=0;k<attr.count;k+=Math.ceil(attr.count/96)){
                    v.fromBufferAttribute(attr,k).applyMatrix4(mesh.matrixWorld).project(camera);
                    if(Math.abs(v.x)>.98 || Math.abs(v.y)>.96 || Math.abs(v.z)>1)continue;
                    const score=dx*2*(v.x-p.x)+dy*(v.y-p.y);
                    if(score>best){best=score;target=v.clone()}
                }
            }
            return target;
        });
    }
    function annotate(pixels, anchors, camera, focus, failure, shot){
        targets.length=0;
        const required=Array.isArray(focus) ? focus : [];
        if(!anchors.length && !required.length)return pixels;
        const positions=projectParts(anchors,camera,shot);
        const points=anchors.map((node,i)=>{
            const v=positions[i];
            return {x:(v.x+1)*480,y:(1-v.y)*240,z:v.z,text:node.userData.label};
        }).filter(p=>Math.abs(p.z)<=1 && p.x>0 && p.x<960 && p.y>0 && p.y<480);
        if(required.some(label=>!points.some(p=>p.text===label)))return null;
        if(!points.length)return pixels;
        overlay??=new OffscreenCanvas(960,480).getContext("2d",{willReadFrequently:true});
        if(!overlay)return pixels;
        const c=overlay;
        c.putImageData(new ImageData(new Uint8ClampedArray(pixels.buffer),960,480),0,0);
        c.font="600 22px system-ui";
        c.textAlign="center";c.textBaseline="middle";
        // Keep each callout on one rail throughout playback. Re-sorting by
        // projected position on every frame makes orbiting labels swap places.
        const light=(pixels[0]*.21+pixels[1]*.72+pixels[2]*.07)>145;
        if(!railOrder.length){
            points.sort((a,b)=>a.x-b.x);
            for(let i=0;i+1<points.length;i+=2){
                if(points[i].y>points[i+1].y+12)[points[i],points[i+1]]=[points[i+1],points[i]];
            }
            railOrder.push(...points.map(p=>p.text));
        }
        for(const p of points)if(!railOrder.includes(p.text)&&railOrder.length<4)railOrder.push(p.text);
        const focused=points.some(p=>p.text===focus);
        points.forEach((p,rank)=>{
            const slot=railOrder.indexOf(p.text),i=slot<0?rank:slot;
            const stopped=p.text===failure;
            c.globalAlpha=!stopped && focused && p.text!==focus ? .38 : 1;
            const top=i%2===0, y=top?32:448;
            const x=Math.max(130,Math.min(830,p.x));
            const neighbor=points.find(q=>railOrder.indexOf(q.text)===(i^2));
            const left=neighbor && (p.x===neighbor.x ? i<2 : p.x<neighbor.x);
            const center=neighbor ? (left?Math.min(x,345):Math.max(x,615)) : x;
            c.lineJoin="round";
            const bend=top?Math.min(85,p.y):Math.max(395,p.y);
            c.beginPath();c.moveTo(p.x,p.y);c.lineTo(p.x,bend);c.lineTo(center,top?50:430);
            c.strokeStyle=light?"rgba(255,255,255,.55)":"rgba(5,13,25,.65)";c.lineWidth=4;c.stroke();
            c.strokeStyle=stopped?"#ff6547":light?"#25465a":"#b1d5e8";c.lineWidth=1.5;c.stroke();
            if(shot && p.text===focus){
                c.beginPath();c.arc(p.x,p.y,14,0,Math.PI*2);
                c.fillStyle="rgba(255,205,120,.19)";c.fill();
                c.strokeStyle="#ffdb85";c.lineWidth=2;c.stroke();
            }
            c.fillStyle=stopped?"#ff6547":p.text===focus?"#ffdb85":"#85f5dc";c.beginPath();c.arc(p.x,p.y,5,0,Math.PI*2);c.fill();
            c.strokeStyle="#153341";c.lineWidth=2;c.stroke();
            const title=stopped ? p.text+" · Stopped" : p.text;
            const width=Math.min(220,c.measureText(title).width)+32;
            targets.push({x:center,y,width,text:p.text});
            const active=p.text===focus;
            c.fillStyle=stopped?"#8f2f21":active?"#09534e":light?"rgba(250,253,255,.96)":"rgba(9,20,34,.94)";
            c.beginPath();c.roundRect(center-width/2,y-19,width,38,11);c.fill();
            c.strokeStyle=stopped?"#ff947b":active?"#83f4d9":light?"rgba(16,39,58,.36)":"rgba(181,219,248,.46)";
            c.lineWidth=1.25;c.stroke();
            c.fillStyle=active||stopped||!light?"#f4faff":"#102940";c.fillText(title,center,y,220);
        });
        c.globalAlpha=1;
        return c.getImageData(0,0,960,480).data;
    }
    // Scene-local shortcuts. All geometry still goes through the normal worker limits.
    // External spur pair in XY. Sample both involute flanks from the base
    // circle outward. A little backlash leaves the tooth gap visible.
    function gearPair(parent,n,m,module,depth,left,right){
        if(![n,m].every(k=>Number.isInteger(k)&&k>=18&&k<=64) ||
            ![module,depth].every(x=>Number.isFinite(x)&&x>0))throw Error();
        const pitch=k=>k*module/2;
        function wheel(k,x,material){
            const r=pitch(k),base=r*Math.cos(Math.PI/9),outer=r+module,root=r-1.25*module;
            const start=Math.max(root,base);
            const involute=d=>{
                const t=Math.sqrt(Math.max(0,(d/base)**2-1));
                return t-Math.atan(t);
            };
            const half=d=>.48*Math.PI/k+involute(r)-involute(d);
            const shape=new THREE.Shape();
            const point=(d,a)=>shape.lineTo(d*Math.cos(a),d*Math.sin(a));
            shape.moveTo(root*Math.cos(-Math.PI/k),root*Math.sin(-Math.PI/k));
            for(let j=0;j<k;j++){
                const a=j*2*Math.PI/k;
                if(root<base)point(root,a-half(start));
                for(let h=0;h<=5;h++){
                    const d=start+(outer-start)*h/5;
                    point(d,a-half(d));
                }
                for(let h=5;h>=0;h--){
                    const d=start+(outer-start)*h/5;
                    point(d,a+half(d));
                }
                if(root<base)point(root,a+half(start));
                point(root,a+Math.PI/k);
            }
            shape.closePath();
            const bore=new THREE.Path();
            bore.absarc(0,0,.69*r,0,2*Math.PI,true);
            shape.holes.push(bore);
            const bevel=Math.min(.025*module,.05*depth);
            const geo=new THREE.ExtrudeGeometry(shape,{depth,curveSegments:32,bevelSegments:1,
                bevelSize:bevel,bevelThickness:bevel});
            geo.translate(0,0,-depth/2);
            const gear=new THREE.Mesh(geo,material);
            gear.position.x=x;
            parent.add(gear);
            const hub=new THREE.Mesh(new THREE.CylinderGeometry(.23*r,.23*r,depth*1.32,40),material);
            hub.rotation.x=Math.PI/2;
            gear.add(hub);
            const spoke=new THREE.BoxGeometry(.12*r,1.44*r,.78*depth);
            for(let j=0;j<3;j++){
                const bar=new THREE.Mesh(spoke,material);
                bar.rotation.z=j*Math.PI/3;
                gear.add(bar);
            }
            return gear;
        }
        const a=wheel(n,-pitch(m),left),b=wheel(m,pitch(n),right);
        const drive=angle=>{
            if(!Number.isFinite(angle))throw Error();
            a.rotation.z=angle;
            b.rotation.z=Math.PI-Math.PI/m-angle*n/m;
        };
        drive(0);
        return {a,b,drive};
    }
    function utilities(){
        const add=(parent,node,x,y,z)=>{node.position.set(x,y,z);parent.add(node);return node};
        const shapes=new Map();
        const primitive=(parent,kind,args,material,x=0,y=0,z=0)=>{
            const key=kind+args.join(",");
            if(!shapes.has(key)){
                if(shapes.size>=256)throw Error();
                shapes.set(key,new THREE[kind](...args));
            }
            return add(parent,new THREE.Mesh(shapes.get(key),material),x,y,z);
        };
        return Object.freeze({
            gearPair,
            finish:(name,color)=>{
                const finishes={
                    brass:[0xe7ae53,.82,.28],steel:[0xbccddd,.78,.32],
                    enamel:[0x1c7683,.12,.24],graphite:[0x344358,.53,.44]
                };
                if(!Object.hasOwn(finishes,name))throw Error();
                const [tint,metalness,roughness]=finishes[name];
                return new THREE.MeshStandardMaterial({color:color??tint,metalness,roughness});
            },
            // Profile points are [radius,y]. A partial revolution leaves a cutaway.
            lathe:(p,m,points,arc=Math.PI*2)=>{
                if(!Array.isArray(points)||points.length<2||points.length>128||!(arc>0&&arc<=Math.PI*2))throw Error();
                const g=new THREE.LatheGeometry(points.map(([r,y])=>new THREE.Vector2(r,y)),48,0,arc);
                return add(p,new THREE.Mesh(g,m),0,0,0);
            },
            tube:(p,m,points,r,closed=false)=>{
                if(!Array.isArray(points)||points.length<2||points.length>256)throw Error();
                const path=new THREE.CatmullRomCurve3(points.map(v=>new THREE.Vector3(...v)),closed);
                const g=new THREE.TubeGeometry(path,Math.min(192,Math.max(24,points.length*3)),r,8,closed);
                return add(p,new THREE.Mesh(g,m),0,0,0);
            },
            // One instanced mesh. The caller supplies a local, offset prototype mesh.
            array:(p,mesh,n,axis)=>{
                if(!Number.isInteger(n)||n<1||n>256||!["x","y","z"].includes(axis))throw Error();
                const out=new THREE.InstancedMesh(mesh.geometry,mesh.material,n);
                const rot=new THREE.Matrix4(),dir=new THREE.Vector3();
                dir[axis]=1;
                mesh.updateMatrix();
                for(let i=0;i<n;i++)out.setMatrixAt(i,rot.makeRotationAxis(dir,2*Math.PI*i/n).multiply(mesh.matrix));
                mesh.removeFromParent();
                return add(p,out,0,0,0);
            },
            box:(p,m,w,h,d,...pos)=>primitive(p,"BoxGeometry",[w,h,d],m,...pos),
            ball:(p,m,r,...pos)=>primitive(p,"SphereGeometry",[r,24,16],m,...pos),
            ring:(p,m,r,t,...pos)=>primitive(p,"TorusGeometry",[r,t,8,56],m,...pos),
            drum:(p,m,r,h,...pos)=>primitive(p,"CylinderGeometry",[r,r,h,32],m,...pos),
            rod:(p,m,r,a,b)=>{
                const rod=primitive(p,"CylinderGeometry",[r,r,1,12],m);
                const axis=new THREE.Vector3(0,1,0),delta=new THREE.Vector3();
                rod.link=(from,to)=>{
                    delta.subVectors(to,from);
                    rod.scale.y=delta.length();
                    rod.position.lerpVectors(from,to,.5);
                    rod.quaternion.setFromUnitVectors(axis,delta.normalize());
                };
                rod.link(a,b);
                return rod;
            },
            metal:(color,metalness=.48,roughness=.32)=>new THREE.MeshStandardMaterial({color,metalness,roughness}),
            mesh:(parent,geometry,material,x=0,y=0,z=0)=>add(parent,new THREE.Mesh(geometry,material),x,y,z),
            part:(parent,name,x=0,y=0,z=0)=>{
                const g=add(parent,new THREE.Group(),x,y,z);
                g.userData.part=g.userData.label=name;
                return g;
            },
            radial:(parent,n,axis,fill)=>{
                if(!Number.isInteger(n)||n<1||n>256||!["x","y","z"].includes(axis))throw Error();
                for(let i=0;i<n;i++){
                    const pivot=add(parent,new THREE.Group(),0,0,0);
                    pivot.rotation[axis]=2*Math.PI*i/n;
                    fill(pivot,i);
                }
            }
        });
    }
    // Optional planar constraint. Geometry, materials, camera and timing remain scene-authored.
    function sliderCrank(crank,rod,piston,r,length){
        if(!Number.isFinite(r) || !Number.isFinite(length) || !(length>r && r>0))throw Error();
        const id="crank-"+crank.id;
        function pin(body,y,name){
            const marker=new THREE.Object3D();
            marker.position.y=y;
            marker.userData.joint=id+name;
            body.add(marker);
        }
        pin(crank,r,"big");pin(rod,-length/2,"big");
        pin(rod,length/2,"small");pin(piston,0,"small");
        return angle=>{
            const x=r*Math.sin(angle), y=r*Math.cos(angle);
            const rise=Math.sqrt(length*length-x*x);
            crank.rotation.z=-angle;
            rod.position.set(x/2,y+rise/2,0);
            rod.rotation.z=Math.atan2(x,rise);
            piston.position.set(0,y+rise,0);
        };
    }
    let centered=-1, detailScale=1;
    let renderer, scene, camera, update, fitted=false, scale=1, azimuth=0;
    self.onmessage=({data:[t,u,focus,angle,options={}]})=>{
        try {
            if(!renderer){
                const canvas=new OffscreenCanvas(960,480);
                renderer=new THREE.WebGLRenderer({canvas,antialias:true,preserveDrawingBuffer:true});
                scene=new THREE.Scene();
                camera=new THREE.PerspectiveCamera(45,2,.01,1000);
                update=build(THREE,scene,camera,sliderCrank,utilities());
                if(scene.userData.orbit===true){
                    const origin=camera.position.clone(), axis=new THREE.Vector3(0,1,0);
                    const animate=update;
                    update=(t,u,v,r)=>{
                        animate(t,u,v,r);
                        camera.position.copy(origin).applyAxisAngle(axis,azimuth+(u-.35)*Math.PI*1.7);
                        camera.lookAt(0,0,0);
                    };
                }
                if(scene.userData.studio===true)studio(scene);
            }
            // Determine one lens setting for all playback and export frames.
            const fit=!fitted && scene.userData.autoFit!==false;
            let lens=1.95;
            function sample(time,value,measure){
                const poses=measure?[]:retime(time,value,options);
                update(options.stalled ? 0 : time,value,options.values ?? [.5,.5],options.result);
                let count=0,triangles=0;
                const anchors=[],nodes=[];
                const names=options.names??[];
                scene.traverse(node=>{
                    if(++count>1500)throw Error();
                    if(!measure && (names.length || options.audit) && node!==scene)nodes.push(node);
                    const label=node.userData?.label;
                    if(anchors.length<4 && typeof label==="string" && label.length>0 && label.length<=24 && node.visible
                        && !anchors.some(a=>a.userData.label===label))anchors.push(node);
                    if(!node.geometry)return;
                    const vertices=node.geometry.index?.count??node.geometry.attributes.position?.count;
                    triangles+=vertices*(node.count??1)/3;
                    if(!Number.isFinite(triangles)||triangles>200000||node.material?.isShaderMaterial)throw Error();
                });
                if(!measure && options.audit && !connected(nodes)){send("joint");return}
                const gl=renderer.getContext(), w=960*4;
                if(gl.isContextLost())throw Error();
                const raw=new Uint8Array(w*480), pixels=new Uint8Array(raw.length);
                // Deterministic six-second dolly arc. Exclude it from motion and
                // slider audits so camera motion cannot pass a static subject.
                const arc=!options.stalled && scene.userData.cameraArc===true && !options.audit && scene.userData.orbit!==true
                    && !options.yaw && !options.pitch && (options.zoom??1)===1 && !focus && !angle
                    ? .12*Math.sin(t*Math.PI/3) : 0;
                // Every shot starts and ends on the same wide composition.
                // Time comes from the speech buffer, independent of animation speed.
                const shot=!measure && options.duration>0;
                const phase=shot ? Math.max(0,Math.min(1,options.progress||0)) : 0;
                const ramp=Math.min(.32,.85/(options.duration||1));
                const edge=Math.min(1,Math.min(phase,1-phase)/ramp);
                const ease=edge*edge*(3-2*edge);
                const restore=nodes.length && (shot || options.edits || options.explode || options.hidden?.length || options.solo>=0)
                    ? arrange(nodes,anchors,names,options,poses,shot?ease:0) : null;
                const travel=shot ? ease : 1;
                const sweep=shot ? .13*ease*(phase*2-1) : 0;
                const yaw=angle+(options.yaw||0)+arc+sweep, pitch=options.pitch||0;
                const pose=yaw||pitch||(!measure && options.center>=0) ? camera.clone() : null;
                if(pose && (yaw||pitch)){
                    const axis=new THREE.Vector3(0,1,0);
                    const direction=camera.getWorldDirection(new THREE.Vector3());
                    const target=camera.position.clone().addScaledVector(direction,-camera.position.dot(direction));
                    const rotation=new THREE.Quaternion().setFromAxisAngle(axis,yaw)
                        .multiply(new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1,0,0).applyQuaternion(camera.quaternion),pitch));
                    camera.position.sub(target).applyQuaternion(rotation).add(target);
                    camera.quaternion.premultiply(rotation);
                }
                // A stage pivot can sit at the origin, far from its visible meshes.
                // Pan in the camera plane so orbit, labels and ray casting share one view.
                if(!measure && options.center!==centered){
                    centered=options.center;
                    detailScale=0;
                }
                if(!measure && centered>=0 && centered<names.length){
                    scene.updateMatrixWorld(true);
                    camera.updateMatrixWorld(true);
                    const box=new THREE.Box3(), transform=new THREE.Matrix4();
                    scene.traverseVisible(node=>{
                        if(!node.isMesh || stage(node,names)!==options.center)return;
                        if(!node.geometry.boundingBox)node.geometry.computeBoundingBox();
                        transform.multiplyMatrices(camera.matrixWorldInverse,node.matrixWorld);
                        box.union(node.geometry.boundingBox.clone().applyMatrix4(transform));
                    });
                    if(!box.isEmpty()){
                        const center=box.getCenter(new THREE.Vector3());
                        // Fit once per selection. Recomputing the lens every frame makes
                        // rotating parts pulse. Keep manual scroll zoom multiplicative.
                        if(!detailScale){
                            const size=box.getSize(new THREE.Vector3());
                            const span=-2*(shot ? box.max.z : center.z)*Math.tan(camera.fov*Math.PI/360)/(camera.zoom*scale);
                            detailScale=Math.max(1,Math.min(16,.68*span/Math.max(.001,size.y,size.x/camera.aspect)));
                        }
                        camera.translateX(center.x*travel);
                        camera.translateY(center.y*travel);
                    }
                }
                const zoom=camera.zoom;
                camera.zoom=measure ? zoom : zoom*scale*(options.zoom??1)*(options.explode ? .68 : 1)
                    *(centered>=0 ? (shot ? 1+travel*(Math.min(3.4,detailScale||1)-1) : detailScale||1) : 1);
                camera.updateProjectionMatrix();
                renderer.render(scene,camera);
                gl.readPixels(0,0,960,480,gl.RGBA,gl.UNSIGNED_BYTE,raw);
                if(measure){
                    lens=Math.min(lens,framing(raw,anchors.length));
                    camera.zoom=zoom;
                    camera.updateProjectionMatrix();
                    return raw;
                }
                // Reject a cropped linkage in normal playback even if a visual vote prefers
                // a larger subject. Diagnostic angles and deliberate viewer zoom are exempt.
                if(options.audit && initialJoints.length && !angle && !pitch && touchesEdge(raw)){
                    camera.zoom=zoom;
                    camera.updateProjectionMatrix();
                    send("visibility");return;
                }
                for(let i=0;i<480;i++)pixels.set(raw.subarray(i*w,(i+1)*w),(479-i)*w);
                const visible=anchors.filter(a=>{
                    const i=names.indexOf(a.userData.label);
                    return options.edits?.[i]?.opacity!==0 && !options.hidden?.includes(i) && (!(options.solo>=0)||options.solo===i);
                });
                const output=options.bare ? pixels : annotate(pixels,visible,camera,focus,options.failure,shot);
                const selected=options.hit ? pick(options.hit,names,nodes.filter(n=>n.isMesh && n.visible && stage(n,names)>=0)) : null;
                if(restore)restore();
                camera.zoom=zoom;
                camera.updateProjectionMatrix();
                if(pose){camera.position.copy(pose.position);camera.quaternion.copy(pose.quaternion)}
                if(!output)send("stages");
                else if(options.hit)send(selected);
                else send(output.buffer,[output.buffer]);
            }
            if(fit){
                // A train or other moving detail can be hidden behind the subject.
                // Choose a visible opening angle only for host-controlled orbits.
                if(scene.userData.orbit===true){
                    let best=-1, angle=0;
                    for(const offset of [0,Math.PI,Math.PI/2,-Math.PI/2]){
                        azimuth=offset;
                        const a=sample(0,.35,true), b=sample(1.37,.35,true);
                        let change=0;
                        for(let i=0;i<a.length;i+=16){
                            if(Math.abs(a[i]-b[i])+Math.abs(a[i+1]-b[i+1])+Math.abs(a[i+2]-b[i+2])>48)change++;
                        }
                        if(change>best){best=change;angle=offset}
                    }
                    azimuth=angle;
                }else{
                    sample(0,.35,true);
                    sample(1.37,.35,true);
                }
                sample(0,0,true);
                sample(0,1,true);
                scale=Math.abs(lens-1)>.025 ? lens : 1;
            }
            fitted=true;
            sample(t,u,false);
        }catch{send(null)}
    };
})();
