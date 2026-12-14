import Foundation

/// The canvas's fixed page (ADR 0036, docs/design/board.md): the board's look in HTML. A dot
/// grid on the glass, the title with a dot of ink, and the frame the brain's page is written
/// into, dashed while it loads, with Morse's cursor by the newest part. Its colors are CSS
/// variables, light or dark with the system, which the brain's pages use too. Its CSP allows
/// nothing to load. Its script runs in Morse's own script world, not the page's: page content
/// runs no JavaScript.
enum PageShell {
    static func html() -> String {
        let room = Int(BoardStyle.shadowRoom)
        let content = BoardStyle.content
        let curve = BoardMotion.view.curve.css
        let view = Int(BoardMotion.view.duration * 1000)
        let ease = BoardMotion.piece.curve.css
        return """
            <!doctype html><html><head><meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="\(csp)">
            <style>
            :root { color-scheme: light dark; \(CanvasTheme.light.css)
              --ink: var(--accent); --chalk: var(--fg); --dim: var(--muted); --box: var(--surface); }
            @media (prefers-color-scheme: dark) { :root { \(CanvasTheme.dark.css) } }
            html, body { margin: 0; background: transparent; overflow: hidden; }
            #panel { position: absolute; left: \(room)px; top: \(room)px; width: \(Int(BoardStyle.morse.size.width))px;
              height: \(Int(BoardStyle.panelHeight(content: 0)))px; border-radius: \(Int(BoardStyle.corner))px; overflow: hidden;
              font: 15px/1.45 -apple-system, system-ui, sans-serif; color: var(--fg);
              transition: height \(view)ms \(curve); }
            #grid { position: absolute; inset: 0; background-image: radial-gradient(circle, var(--dot) 1px, transparent 1.5px);
              background-size: \(Int(BoardStyle.gridStep))px \(Int(BoardStyle.gridStep))px; }
            #title { position: absolute; left: \(Int(BoardStyle.margin) + 1)px; right: \(Int(BoardStyle.margin))px;
              top: \(Int(BoardStyle.titleY))px; display: flex; gap: 7px; align-items: center;
              font: 600 12px/18px -apple-system, system-ui, sans-serif; color: var(--fg); white-space: nowrap; }
            #title::before { content: ""; flex: none; width: 7px; height: 7px; border-radius: 50%; background: var(--accent); }
            #title span { overflow: hidden; text-overflow: ellipsis; }
            #frame { position: absolute; left: \(Int(BoardStyle.margin))px; right: \(Int(BoardStyle.margin))px;
              top: \(Int(BoardStyle.top))px; bottom: \(Int(BoardStyle.margin))px; box-sizing: border-box;
              border-radius: \(Int(BoardStyle.frameCorner))px; overflow: hidden; background: var(--card);
              box-shadow: 0 6px 18px rgb(0 0 0 / 0.1), inset 0 0 0 1px rgb(0 0 0 / 0.07);
              transition: background-color 200ms \(ease), box-shadow 200ms \(ease); }
            @media (prefers-color-scheme: dark) {
              #title span { text-shadow: 0 0 2px rgb(0 0 0 / 0.8); }
              #frame { box-shadow: 0 6px 18px rgb(0 0 0 / 0.32), inset 0 0 0 1px rgb(255 255 255 / 0.08); } }
            #frame.loading { background-color: transparent; box-shadow: inset 0 0 0 1.5px transparent; }
            #frame.loading::after { content: ""; position: absolute; inset: 0; border-radius: inherit;
              border: 1.5px dashed var(--accent); opacity: 0.7; }
            #page { position: absolute; left: \(Int(BoardStyle.pad))px; top: \(Int(BoardStyle.pad))px;
              width: \(Int(content.width))px; transform-origin: 0 0; }
            #page > * { animation: morse-enter 200ms \(ease) both; }
            #page > .kept, #page > style { animation: none; }
            @keyframes morse-enter { from { opacity: 0; transform: translateY(4px) scale(0.98); } }
            #page h1, #page h2, #page h3 { color: var(--fg); font-size: 17px; margin: 0 0 8px; }
            #page p { margin: 0 0 10px; }
            #page > :last-child { margin-bottom: 0; }
            #page table { border-collapse: collapse; width: 100%; }
            #page td, #page th { border-bottom: 1px solid var(--line); padding: 6px 10px; text-align: left; }
            #page th { font-weight: 600; }
            #page [data-step] { transition: color 200ms ease, border-color 200ms ease, fill 200ms ease, stroke 200ms ease; }
            #page .lit, #page .lit * { color: var(--accent) !important; border-color: var(--accent) !important; }
            #page svg .lit, #page svg .lit * { stroke: var(--accent); }
            #page svg text.lit, #page svg .lit text, #page svg .lit tspan { fill: var(--accent); stroke: none; }
            #cursor { position: absolute; left: 0; top: 0; width: 20px; height: 20px; pointer-events: none;
              filter: drop-shadow(0 1px 1.5px rgb(0 0 0 / 0.25)); transition: transform \(view)ms \(curve); }
            @media (prefers-reduced-motion: reduce) { #page > * { animation-name: morse-fade; }
              #panel, #cursor { transition: none; } }
            #panel.still, #panel.still * { animation: none !important; transition: none !important; }
            @keyframes morse-fade { from { opacity: 0; } }
            </style></head>
            <body><div id="panel"><div id="grid"></div><div id="title"><span></span></div>
            <div id="frame" class="loading"><div id="page"></div></div>
            <svg id="cursor" viewBox="0 0 20 20"><path d="M2 2 L16.3 9.4 L9.7 10.9 L6.8 17.5 Z"
              style="fill: var(--accent); stroke: white; stroke-width: 1.3; stroke-linejoin: round"/></svg></div></body></html>
            """
    }

    /// Nothing loads: no scripts, frames, fetches, fonts or images, but inline styles and
    /// `data:` images.
    static let csp =
        "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src 'none'; "
        + "script-src 'none'; connect-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'"

    /// Morse's functions, in its own script world: the sanitizer (`PageSanitizer`), then
    /// `open`, `show` (cleans what the brain wrote, keeps the parts already shown in place and
    /// adds what's new), `light` (puts the ink on one step) and `leave`. Each answers with the
    /// panel's height for what's on the page.
    static var script: String {
        let c = BoardStyle.content
        return """
            const CONTENT_W = \(Int(c.width)), CONTENT_H = \(Int(c.height)), PAD = \(Int(BoardStyle.pad));
            const CHROME = \(Int(BoardStyle.chrome)), MIN_H = \(Int(BoardStyle.panelHeight(content: 0))),
              MAX_H = \(Int(BoardStyle.morse.size.height));

            """ + functions + PageSanitizer.script
    }

    private static let functions = #"""
        const panel = document.getElementById("panel");
        const page = document.getElementById("page");
        const frame = document.getElementById("frame");
        const cursor = document.getElementById("cursor");
        // Reduced motion: no animation in the page, and SMIL elements are taken out.
        let reduce = false;
        function open(title, reduced) {
          reduce = reduced;
          if (reduced) panel.classList.add("still");
          document.querySelector("#title span").textContent = title;
          point(frame.offsetLeft + frame.offsetWidth * 0.45, frame.offsetTop + frame.offsetHeight * 0.5);
          return size();
        }
        // The panel's height for what's on the page, with the frame round it. A page taller or
        // wider than the frame holds is scaled down, to 85% at most, then cut.
        function size() {
          let h = 0;
          if (page.childNodes.length) {
            page.style.transform = "";
            const s = Math.max(0.85, Math.min(1, CONTENT_W / Math.max(1, page.scrollWidth), CONTENT_H / Math.max(1, page.scrollHeight)));
            page.style.transform = s < 1 ? `scale(${s})` : "";
            h = Math.min(CONTENT_H, page.scrollHeight * s);
          }
          const height = Math.min(MAX_H, Math.max(MIN_H, Math.round(CHROME + h)));
          panel.style.height = height + "px";
          return height;
        }
        // Morse's cursor, its tip at (x, y) in the panel.
        function point(x, y) {
          cursor.style.transform = `translate(${Math.round(x - 2)}px, ${Math.round(y - 2)}px)`;
        }
        // The cursor to the bottom-right corner of `els`, where it lands in the frame.
        function pointAt(els) {
          if (!els.length) return;
          const f = frame.getBoundingClientRect(), p = panel.getBoundingClientRect();
          let r = null;
          for (const e of els) {
            const b = e.getBoundingClientRect();
            r = r ? { right: Math.max(r.right, b.right), bottom: Math.max(r.bottom, b.bottom) } : { right: b.right, bottom: b.bottom };
          }
          const x = Math.min(r.right, f.right - 20) - 6, y = Math.min(r.bottom, f.top + CONTENT_H + PAD) - 6;
          point(x - p.left, y - p.top);
        }
        function show(html) {
          const t = document.createElement("template");
          t.innerHTML = html;
          clean(t.content);
          const parts = [...t.content.childNodes].filter(n => n.nodeType === 1 || n.textContent.trim());
          if (parts.length) frame.classList.remove("loading");
          const lit = [...page.querySelectorAll(".lit")].map(e => e.dataset.step);
          // Parts already shown stay; the last may have grown, so it's replaced without a fade.
          const kept = Math.max(0, page.childNodes.length - 1);
          while (page.childNodes.length > kept) page.lastChild.remove();
          parts.slice(kept).forEach((p, i) => {
            if (i === 0 && kept > 0 || p.nodeType !== 1) { if (p.nodeType === 1) p.classList.add("kept"); }
            page.appendChild(p);
          });
          for (const s of lit) light(Number(s));
          const height = size();
          const last = [...page.children].filter(e => e.tagName !== "STYLE").pop();
          if (!lit.length && last) pointAt(newest(last));
          return height;
        }
        // The newest part: a table's or list's last row, else the element itself.
        function newest(el) {
          const rows = el.querySelectorAll("tr, li");
          return rows.length ? [rows[rows.length - 1]] : [el];
        }
        function light(step) {
          for (const e of page.querySelectorAll(".lit")) e.classList.remove("lit");
          const lit = [...page.querySelectorAll(`[data-step="${step}"]`)];
          for (const e of lit) e.classList.add("lit");
          pointAt(lit);
          return size();
        }
        function leave() { return size(); }
        """#
}
