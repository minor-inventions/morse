#if DEBUG
    import CoreGraphics
    import Foundation
    import MorseContext
    import MorseDo

    /// A headless Chrome with pages the real agent sees and acts on in `just do-suite-pages`, in place of the
    /// screen. Nothing shows, and the Mac's own input isn't touched. Asked over its debugging pipe, so
    /// Morse opens no connection of its own.
    actor HiddenBrowser {
        private let chrome = Process()
        private let (asks, answers) = (Pipe(), Pipe())
        /// Off the actor: a Chrome that stops reading fills the pipe, and a write to it then waits.
        private let writes = DispatchQueue(label: "hidden-browser.writes")
        private var sent = 0
        private var waiting: [Int: CheckedContinuation<Data, any Error>] = [:]
        private var unread = Data()

        /// Chrome, keeping what it stores in `profile`.
        init(profile: URL) throws {
            // Chrome takes requests on descriptor 3 and answers on 4, which `Process` can't set itself.
            chrome.executableURL = URL(fileURLWithPath: "/bin/sh")
            chrome.arguments = [
                "-c", #"exec "$0" "$@" 3<&0 4>&1 </dev/null >/dev/null 2>&1"#,
                "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                "--headless", "--no-first-run", "--disable-gpu", "--remote-debugging-pipe",
                "--disable-background-timer-throttling", "--disable-renderer-backgrounding",
                "--user-data-dir=\(profile.path)", "about:blank",
            ]
            (chrome.standardInput, chrome.standardOutput) = (asks, answers)
            // A Chrome that quit mid-run fails its pages, not Morse.
            signal(SIGPIPE, SIG_IGN)
            try chrome.run()
            let (heard, more) = AsyncStream<Data>.makeStream()
            answers.fileHandleForReading.readabilityHandler = { more.yield($0.availableData) }
            Task { [weak self] in
                for await data in heard {
                    guard !data.isEmpty, let self else { break }
                    await self.take(data)
                }
                await self?.fail()
            }
        }

        func quit() {
            answers.fileHandleForReading.readabilityHandler = nil
            fail()
            chrome.terminate()
            let pid = chrome.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [chrome] in
                if chrome.isRunning { kill(pid, SIGKILL) }
            }
            chrome.waitUntilExit()
        }

        /// Answers end in a zero byte, and can come in pieces.
        private func take(_ data: Data) {
            unread += data
            while let end = unread.firstIndex(of: 0) {
                let message = Data(unread[..<end])
                unread = Data(unread[(end + 1)...])
                guard let reply = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
                    let id = reply["id"] as? Int, let asked = waiting.removeValue(forKey: id)
                else { continue }
                if let error = reply["error"] as? [String: Any] {
                    asked.resume(
                        throwing: HiddenPage.Failure(why: error["message"] as? String ?? "Chrome refused it"))
                } else {
                    asked.resume(returning: message)
                }
            }
        }

        private func fail() {
            for asked in waiting.values { asked.resume(throwing: HiddenPage.Failure(why: "Chrome quit")) }
            waiting = [:]
        }

        @discardableResult
        func call(_ method: String, _ params: sending [String: Any] = [:], page: String? = nil) async throws -> Data {
            sent += 1
            let id = sent
            var ask: [String: Any] = ["id": id, "method": method, "params": params]
            if let page { ask["sessionId"] = page }
            let data = try JSONSerialization.data(withJSONObject: ask) + [0]
            return try await withCheckedThrowingContinuation { asked in
                waiting[id] = asked
                let pipe = asks.fileHandleForWriting
                writes.async { [weak self] in
                    do { try pipe.write(contentsOf: data) } catch { Task { await self?.fail() } }
                }
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(60))  // timing-ok: a stuck Chrome fails its page, not the run
                    await self?.giveUp(id)
                }
            }
        }

        private func giveUp(_ id: Int) {
            waiting.removeValue(forKey: id)?.resume(throwing: HiddenPage.Failure(why: "Chrome didn't answer"))
        }
    }

    /// One page of a `HiddenBrowser`.
    struct HiddenPage: Sendable {
        struct Failure: Error { let why: String }

        static let size = CGSize(width: 1280, height: 800)
        static let frame = CGRect(origin: .zero, size: size)
        /// Stands for Chrome's process wherever a step asks whose window it is.
        static let pid: Int32 = 1

        private let browser: HiddenBrowser
        private let target: String
        private let session: String

        private struct Reply<Result: Decodable>: Decodable { let result: Result }

        /// A new page at `address`.
        static func open(_ address: String, in browser: HiddenBrowser) async throws -> HiddenPage {
            struct Target: Decodable { let targetId: String }
            struct Session: Decodable { let sessionId: String }
            let made = try await browser.call("Target.createTarget", ["url": "about:blank"])
            let target = try JSONDecoder().decode(Reply<Target>.self, from: made).result.targetId
            let joined = try await browser.call("Target.attachToTarget", ["targetId": target, "flatten": true])
            let session = try JSONDecoder().decode(Reply<Session>.self, from: joined).result.sessionId
            let page = HiddenPage(browser: browser, target: target, session: session)
            try await page.call("Page.enable")
            try await page.call("Emulation.setFocusEmulationEnabled", ["enabled": true])
            try await page.call(
                "Emulation.setDeviceMetricsOverride",
                ["width": Int(size.width), "height": Int(size.height), "deviceScaleFactor": 1, "mobile": false])
            try await page.call("Page.addScriptToEvaluateOnNewDocument", ["source": script])
            try await page.call("Page.navigate", ["url": address])
            for _ in 0..<100 {
                if (try? await page.value("document.readyState === 'complete' && !!document.body.children.length"))
                    == true
                {
                    return page
                }
                try await Task.sleep(for: .milliseconds(100))  // timing-ok: waits for the page to load
            }
            throw Failure(why: "the page never loaded")
        }

        func close() async { _ = try? await browser.call("Target.closeTarget", ["targetId": target]) }

        @discardableResult
        func call(_ method: String, _ params: sending [String: Any] = [:]) async throws -> Data {
            try await browser.call(method, params, page: session)
        }

        private struct Evaluated: Decodable {
            struct Inner: Decodable { let value: String? }
            let result: Inner
        }

        /// What `expression` gives, decoded.
        func value<T: Decodable & Sendable>(_ expression: String, as type: T.Type = T.self) async throws -> T {
            let data = try await call(
                "Runtime.evaluate", ["expression": "JSON.stringify(\(expression))", "returnByValue": true])
            guard let text = try JSONDecoder().decode(Reply<Evaluated>.self, from: data).result.result.value else {
                throw Failure(why: "no value from the page")
            }
            return try JSONDecoder().decode(T.self, from: Data(text.utf8))
        }

        func picture() async throws -> Data {
            struct Shot: Decodable { let data: Data }
            let data = try await call("Page.captureScreenshot", ["format": "jpeg", "quality": 70])
            return try JSONDecoder().decode(Reply<Shot>.self, from: data).result.data
        }

        static func quoted(_ text: String) -> String {
            String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self)
        }
    }

    // What the page is asked: its controls and words as Accessibility gives them, and the few actions
    // Accessibility performs. A pressed pop-up shows its choices as a menu, as macOS does.
    extension HiddenPage {
        static let script = #"""
            window.__morse = (() => {
              let kept = [];
              const clean = t => (t || "").replace(/\s+/g, " ").trim(), clip = t => t.length <= 80 ? t : t.slice(0, 79) + "…";
              const kinds = { tab: "tab", switch: "switch", menuitem: "menu item", radio: "radio button", checkbox: "checkbox", link: "link" };
              function role(el) {
                const own = kinds[el.getAttribute("role")]; if (own) return own;
                if (el.tagName === "A") return "link"; if (el.tagName === "SELECT") return "pop-up button"; if (el.tagName === "TEXTAREA") return "text area";
                if (el.tagName === "BUTTON") return el.hasAttribute("aria-pressed") ? "checkbox" : el.getAttribute("aria-haspopup") ? "menu button" : "button";
                return { checkbox: "checkbox", radio: "radio button", range: "slider", search: "search field", button: "button", submit: "button", password: "secure text field" }[el.type] || "text field";
              }
              const label = el => clip(clean(el.getAttribute("aria-label") || [...(el.labels || [])].map(l => l.textContent).join(" ")
                || (["BUTTON", "A"].includes(el.tagName) ? el.textContent : "") || el.placeholder || el.title));
              function value(el) {
                for (const a of ["aria-pressed", "aria-checked", "aria-selected"]) if (el.hasAttribute(a)) return el.getAttribute(a) === "true" ? "1" : "0";
                if (["checkbox", "radio"].includes(el.type)) return el.checked ? "1" : "0";
                if (el.tagName === "SELECT") return clean(el.selectedOptions[0]?.textContent);
                return ["INPUT", "TEXTAREA"].includes(el.tagName) ? el.value : null;
              }
              const box = el => { const r = el.getBoundingClientRect(); return [r.x, r.y, r.width, r.height]; };
              const about = el => ({ role: role(el), label: label(el) || null, value: value(el), box: box(el) });
              const sel = "button,a[href],input:not([type=hidden]),select,textarea,[role=button],[role=menuitem],[role=tab],[role=switch]";
              function menu(el) {
                document.querySelector(".__menu")?.remove();
                const [x, y, , h] = box(el), list = document.createElement("div");
                list.className = "__menu"; list.style = `position:fixed;left:${x}px;top:${Math.min(y + h, innerHeight - 30 * el.options.length - 8)}px;z-index:9999;background:#fff;border:1px solid #999;display:flex;flex-direction:column`;
                for (const o of el.options) { const b = document.createElement("button"); b.setAttribute("role", "menuitem"); b.textContent = o.textContent;
                  b.onclick = e => { e.stopPropagation(); list.remove(); el.value = o.value; el.dispatchEvent(new Event("input", { bubbles: true })); el.dispatchEvent(new Event("change", { bubbles: true })); };
                  list.append(b); }
                document.body.append(list);
              }
              document.addEventListener("mousedown", e => { const s = e.target.closest?.("select"); if (s) { e.preventDefault(); menu(s); } }, true);
              const at = n => { const k = kept[n - 1]; if (!k || !k.el.isConnected) return null;
                const now = about(k.el); return now.label === k.was.label && now.box.every((v, i) => Math.abs(v - k.was.box[i]) <= 2) ? k.el : null; };
              return {
                read() {
                  const els = [...document.querySelectorAll(sel)].filter(el => { const [, , w, h] = box(el); return w > 0 && h > 0; }).slice(0, 120);
                  kept = els.map(el => ({ el, was: about(el) }));
                  const words = [], walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
                  while (walk.nextNode() && words.length < 120) { const n = walk.currentNode, p = n.parentElement, t = clean(n.textContent);
                    if (!t || ["SCRIPT", "STYLE", "OPTION", "TEXTAREA"].includes(p.tagName)) continue;
                    const r = document.createRange(); r.selectNodeContents(n); const b = r.getBoundingClientRect();
                    if (b.width > 0 && b.bottom > 0 && b.top < innerHeight) words.push({ text: clip(t), box: [b.x, b.y, b.width, b.height] }); }
                  return { title: document.title, controls: kept.map(k => k.was), words };
                },
                find() { let bar = document.querySelector(".__find");
                  if (!bar) { bar = document.createElement("input"); bar.type = "search"; bar.className = "__find"; bar.setAttribute("aria-label", "Find in page");
                    bar.style = "position:fixed;top:0;right:40px;z-index:9999;width:260px;background:#fff";
                    const seek = () => { const y = scrollY, text = bar.value; getSelection().removeAllRanges(); if (text) window.find(text, false, false, true); bar.focus(); };
                    bar.addEventListener("input", seek); bar.addEventListener("keydown", e => { e.stopPropagation(); if (e.key === "Escape") bar.remove(); });
                    document.documentElement.append(bar); }
                  bar.focus(); bar.select(); return true; },
                press(n) { const el = at(n); if (!el) return false; if (el.tagName !== "SELECT") el.click(); return true; },
                options(n) { const el = at(n); return el?.tagName === "SELECT" ? [...el.options].filter(o => !o.disabled).map(o => clean(o.textContent)) : null; },
                choose(n, i) { const el = at(n); if (!el) return false; const o = [...el.options].filter(o => !o.disabled)[i]; if (!o) return false; if (o.selected) return true; o.selected = true; el.dispatchEvent(new Event("input", { bubbles: true })); el.dispatchEvent(new Event("change", { bubbles: true })); return true; },
                focus(n) { const el = at(n); if (!el) return false; el.focus(); return document.activeElement === el; },
                set(n, text) { const el = at(n); if (!el) return false; el.focus(); el.value = text; el.dispatchEvent(new Event("input", { bubbles: true })); return el.value === text; },
                all(n) { const el = at(n); if (!el || !el.select) return false; el.select(); return true; },
                text(n) { const el = n ? at(n) : document.activeElement; return el && "value" in el && el.type !== "password" ? el.value : null; },
                focused(n) { return document.activeElement === at(n); },
                hit(x, y) { const under = x === undefined ? document.activeElement : document.elementFromPoint(x, y); if (!under) return null;
                  const el = under.closest(sel) || (under.closest("label")?.control ?? null);
                  return el ? { ...about(el), own: true } : { role: "group", label: clip(clean(under.innerText)), value: null, box: [0, 0, 0, 0], own: false }; },
                whole() { const el = document.activeElement; return el?.tagName === "TEXTAREA" && el.value.length > 0 && el.selectionStart === 0 && el.selectionEnd === el.value.length; },
                state() { return document.title + scrollY + document.body.innerHTML.length + document.body.innerText; },
              };
            })();
            """#
    }
#endif
