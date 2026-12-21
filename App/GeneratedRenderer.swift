import MorseShell
import MorseVisuals
import WebKit

// Only app resources are shared. Each program still runs in a fresh, isolated worker.
private struct RendererScripts: Sendable {
    let page, library, runtime: String

    static let bundled: RendererScripts? = {
        func script(_ name: String) -> String? {
            guard let file = Bundle.main.url(forResource: name, withExtension: "js", subdirectory: "Spatial") else {
                return nil
            }
            return try? String(contentsOf: file, encoding: .utf8)
        }
        guard let page = script("generated"), let library = script("three.min"), let runtime = script("worker")
        else { return nil }
        return RendererScripts(page: page, library: library, runtime: runtime)
    }()
}

extension SpatialHost {
    static func prepareRenderer() {
        Task.detached(priority: .utility) { _ = RendererScripts.bundled }
    }

    func makeGeneratedView(source: String) -> OfflineCanvasView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = OfflineCanvasView(frame: CGRect(x: 0, y: 0, width: 960, height: 480), configuration: config)
        ready = false
        view = web
        failureObservation = web.observe(\.title) { [weak self, weak web] _, _ in
            Task { @MainActor in
                guard let self, let web, self.view === web, web.title == "stopped" else { return }
                self.failed = true
            }
        }
        web.navigationDelegate = self
        program = source
        web.loadHTMLString(
            """
            <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; worker-src blob:; connect-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
            <style>body{margin:0;background:#131e27}canvas{display:block;width:100vw;height:100vh}</style>
            <canvas width="960" height="480"></canvas>
            """, baseURL: nil)
        return web
    }

    func startGenerated(_ web: OfflineCanvasView, source: String) {
        guard let scripts = RendererScripts.bundled else { failed = true; return }
        web.evaluateJavaScript(scripts.page) { [weak self, weak web] _, error in
            guard let self, let web, self.view === web else { return }
            guard error == nil else { self.failed = true; return }
            web.callAsyncJavaScript(
                "startScene(library,runtime,program);return true",
                arguments: ["library": scripts.library, "runtime": scripts.runtime, "program": source],
                in: nil, in: .page
            ) { [weak self, weak web] result in
                guard let self, let web, self.view === web else { return }
                guard case .success = result else { self.failed = true; return }
                self.ready = true
                if !self.parameters.isEmpty { self.refresh() }
            }
        }
    }

    static func samples(
        _ source: String, labels: [String] = [], review: Bool = false, extras: Int = 0, preview: Bool = false,
        simulation: Simulation? = nil
    ) async throws
        -> [Data]
    {
        let host = SpatialHost()
        let web = host.makeGeneratedView(source: source)
        defer { web.evaluateJavaScript("shutdown()", completionHandler: nil); web.navigationDelegate = nil }
        // timing-ok: bounded wait for the local worker page.
        for _ in 0..<100 where !host.ready && !host.failed { try await Task.sleep(for: .milliseconds(50)) }
        guard host.ready, !host.failed else { throw VisualError.invalid }
        let values: [String]? = await withCheckedContinuation { continuation in
            web.callAsyncJavaScript(
                "return await probe(labels,review,extras,preview,model)",
                arguments: [
                    "labels": labels, "review": review, "extras": extras, "preview": preview,
                    "model": simulation?.audit ?? [],
                ], in: nil,
                in: .page
            ) {
                result in
                continuation.resume(returning: (try? result.get()) as? [String])
            }
        }
        if let values, values.count == 1, let issue = SpatialQuality(rawValue: values[0]) { throw issue }
        guard let values, values.count == (preview ? 1 : (review ? 9 : 4)) else { throw VisualError.invalid }
        return try values.map {
            guard $0.utf8.count < 1_000_000, let data = Data(base64Encoded: $0) else { throw VisualError.limit }
            return data
        }
    }
}
#if DEBUG
    extension AppModel {
        func testWorker(_ folder: URL) async {
            let simple =
                "function build(T,s,c){c.position.z=4;s.add(new T.Mesh(new T.BoxGeometry(),new T.MeshNormalMaterial()));return (t,u)=>s.rotation.y=u+t}"
            let linkage = """
                function build(T,s,c){
                    c.position.z=4;
                    const a=new T.Group(),b=new T.Group(),label=new T.Object3D();
                    label.userData.label="Fan";a.userData.part="Fan";s.add(a,b,label);
                    a.add(new T.Mesh(new T.BoxGeometry(),new T.MeshNormalMaterial()));
                    for(const parent of [a,b]){
                        const pin=new T.Object3D();pin.userData.joint="pivot";parent.add(pin);
                    }
                    return (t,u)=>{a.rotation.y=u+t;b.position.x=0};
                }
                """
            var report = ""
            for (name, code) in [
                ("cube", simple),
                ("accumulating", simple.replacingOccurrences(of: "rotation.y=u+t", with: "rotation.y+=u+t")),

                (
                    "gears",
                    """
                    function build(T,s,c,R,K){
                        s.userData.studio=true;c.position.set(0,1.6,6);c.lookAt(0,0,0);
                        const {a,b,drive}=K.gearPair(s,24,36,.1,.24,K.finish("brass"),K.finish("steel"));
                        if(Math.abs(b.position.x-a.position.x-3)>1e-6)throw Error();
                        K.box(a,K.finish("enamel"),.13,.14,.05,0,.92,.13);
                        return(t,u)=>{
                            drive(t*(.3+u));
                            if(Math.abs(a.rotation.z*24+(b.rotation.z-Math.PI)*36+Math.PI)>1e-6)throw Error();
                        }
                    }
                    """
                ),
                (
                    "arc-static",
                    simple.replacingOccurrences(of: "c.position.z=4", with: "s.userData.cameraArc=true;c.position.z=4")
                        .replacingOccurrences(of: "u+t", with: "u")
                ),
                (
                    "gear-limit",
                    "function build(T,s,c,R,K){K.gearPair(s,65,24,.1,.2,K.finish('steel'),K.finish('steel'));return()=>{}}"
                ),
                (
                    "crank",
                    """
                    function build(T,s,c,sliderCrank){
                        c.position.z=8;
                        const a=new T.Group(), b=new T.Group(), p=new T.Group();
                        s.add(a,b,p);
                        b.add(new T.Mesh(new T.BoxGeometry(.3,2,.2),new T.MeshNormalMaterial()));
                        const drive=sliderCrank(a,b,p,.8,2);
                        return (t,u)=>drive(t+u);
                    }
                    """
                ),
                (
                    "cropped-linkage",
                    linkage.replacingOccurrences(
                        of: "c.position.z=4", with: "s.userData.autoFit=false;c.position.z=1.4")
                ),
                (
                    "primitives",
                    """
                    function build(T,s,c,R,K){
                        c.position.z=6;s.userData.studio=true;
                        const m=K.metal("#55ccff"),a=new T.Vector3(-1,0,0),b=new T.Vector3(1,0,0);
                        K.drum(s,m,.4,.8,-1);K.ring(s,m,.6,.08,-1);K.box(s,m,.6,.6,.6,1);
                        const pin=K.ball(s,m,.22),rod=K.rod(s,m,.1,a,b);
                        if(pin.geometry!==K.ball(s,m,.22,-1).geometry)throw Error();
                        return (t,u)=>{b.y=Math.sin(t)+u;pin.position.copy(b);rod.link(a,b)};
                    }
                    """
                ),
                (
                    "profile-and-array",
                    """
                    function build(T,s,c,R,K){
                        c.position.set(0,1,6);c.lookAt(0,0,0);s.userData.studio=true;
                        const m=K.metal("#55ccff"),gold=K.metal("#ffaa22");
                        const hub=K.lathe(s,m,[[.2,-.5],[.5,0],[.3,.5]]);
                        hub.rotation.x=Math.PI/2;
                        const blades=K.array(s,K.box(s,gold,.2,.8,.2,0,.9,0),7,"z");
                        if(blades.count!==7||s.children.length!==2)throw Error();
                        const pipe=K.tube(s,m,[[-1,-1,0],[0,-1.5,0],[1,-1,0]],.1);
                        return (t,u)=>{blades.rotation.z=t;pipe.position.x=u};
                    }
                    """
                ),
                ("array-limit", "function build(T,s,c,R,K){K.array(s,new T.Mesh(),257,'z');return ()=>{}}"),
                ("linkage", linkage),
                ("joint-drift", linkage.replacingOccurrences(of: "position.x=0", with: "position.x=t*.1")),
                ("empty-part", linkage.replacingOccurrences(of: "a.userData.part", with: "b.userData.part")),
                (
                    "sliding-pin",
                    linkage.replacingOccurrences(
                        of: "b.position.x=0", with: "b.position.x=t;b.children[0].position.x=-t")
                ),
                ("missing-pin", linkage.replacingOccurrences(of: "[a,b]", with: "[a]")),
                (
                    "studio",
                    """
                    function build(T,s,c){
                        s.userData.studio=true;c.position.z=8;
                        for(let i=0;i<4;i++){
                            const m=new T.Mesh(new T.BoxGeometry(.85,1.9,.9),new T.MeshStandardMaterial({color:"#58ccbe",metalness:.5,roughness:.3}));
                            m.position.x=(i-1.5)*1.6;m.userData.label=["Intake","Compression","Combustion","Exhaust"][i];s.add(m);
                        }
                        return (t,u)=>{s.rotation.y=.12*Math.sin(t)+u*.22};
                    }
                    """
                ),
                ("small", simple.replacingOccurrences(of: "z=4", with: "z=9")),
                (
                    "unfitted",
                    simple.replacingOccurrences(of: "c.position.z=4", with: "s.userData.autoFit=false;c.position.z=9")
                ),
                ("speed", simple.replacingOccurrences(of: "u+t", with: "u*t")),
                ("tiny", simple.replacingOccurrences(of: "z=4", with: "z=55")),
                ("missing-label", simple),
                ("barely-moving", simple.replacingOccurrences(of: "u+t", with: "u+t*0.000001")),
                ("barely-adjustable", simple.replacingOccurrences(of: "u+t", with: "u*0.000001+t")),
                ("static", simple.replacingOccurrences(of: "u+t", with: "u")),
                ("inert-slider", simple.replacingOccurrences(of: "u+t", with: "t")),
                (
                    "offline",
                    "if(typeof fetch!=='undefined'||typeof Worker!=='undefined'||typeof document!=='undefined')throw Error();"
                        + simple
                ), ("timeout", "function build(){while(true){}}"),
                ("geometry", simple.replacingOccurrences(of: "BoxGeometry()", with: "SphereGeometry(1,500,500)")),
                ("blank", "function build(){return ()=>{}}"),
            ] {
                do {
                    let labeled = ["missing-label", "linkage", "joint-drift", "empty-part", "missing-pin"].contains(
                        name)
                    let frames = try await SpatialHost.samples(
                        code, labels: labeled ? ["Fan"] : [], review: name == "linkage" || name == "crank")
                    try frames[0].write(to: folder.appendingPathComponent(name + ".jpg"))
                    report += "\(name) rendered \(Set(frames).count)\n"
                } catch let issue as SpatialQuality { report += "\(name) rejected \(issue.rawValue)\n" } catch {
                    report += "\(name) rejected\n"
                }
                try? Data(report.utf8).write(to: folder.appendingPathComponent("worker.txt"), options: .atomic)
            }
        }
    }
#endif
