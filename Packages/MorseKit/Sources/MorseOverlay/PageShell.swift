import Foundation

/// The canvas's fixed page (ADR 0036): the board's panel in HTML, with a title, a loading
/// state, and a place the brain's page is written into. Its CSP allows nothing to load. Its
/// script runs in Morse's own script world, not the page's: page content runs no JavaScript.
enum PageShell {
    static func html(style: BoardStyle) -> String {
        let room = Int(BoardStyle.shadowRoom)
        let corner = Int(BoardStyle.corner)
        let pad = Int(BoardStyle.pad)
        return """
            <!doctype html><html><head><meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="\(csp)">
            <style>
            :root { --ink: rgb(240 84 41); --chalk: rgb(255 255 255 / 0.82); --dim: rgb(255 255 255 / 0.58);
              --box: rgb(43 43 43); --line: rgb(255 255 255 / 0.18); }
            /* The theme the brain's page colors with (ADR 0039); the panel's design sets the real values. */
            :root { --fg: rgb(255 255 255 / 0.82); --muted: rgb(255 255 255 / 0.58); --accent: var(--ink);
              --surface: rgb(43 43 43); --bg: transparent; }
            html, body { margin: 0; background: transparent; overflow: hidden; }
            #panel { position: absolute; inset: \(room)px; border-radius: \(corner)px; background: rgb(31 31 31);
              box-shadow: 0 12px 32px rgb(0 0 0 / 0.35); padding: \(pad)px; box-sizing: border-box;
              font: 15px/1.45 -apple-system, system-ui, sans-serif; color: var(--chalk); overflow: hidden;
              opacity: 0; transform: scale(0.96);
              transition: opacity 200ms cubic-bezier(0.23, 1, 0.32, 1), transform 200ms cubic-bezier(0.23, 1, 0.32, 1); }
            #panel.in { opacity: 1; transform: none; }
            #panel.out { opacity: 0; transform: scale(0.96);
              transition-duration: 160ms; }
            #title { font-size: 13px; font-weight: 600; color: var(--dim); margin-bottom: 14px; }
            #loading { display: flex; gap: 6px; padding-top: 8px; }
            #loading i { width: 6px; height: 6px; border-radius: 3px; background: var(--dim);
              animation: morse-pulse 1s ease-in-out infinite; }
            #loading i:nth-child(2) { animation-delay: 150ms; } #loading i:nth-child(3) { animation-delay: 300ms; }
            @keyframes morse-pulse { 50% { opacity: 0.25; } }
            #page { position: relative; overflow: hidden; height: calc(100% - 32px); transform-origin: 0 0; }
            #page > * { animation: morse-enter 200ms cubic-bezier(0.23, 1, 0.32, 1) both; }
            #page > .kept, #page > style { animation: none; }
            @keyframes morse-enter { from { opacity: 0; transform: translateY(4px) scale(0.98); } }
            #page h1, #page h2, #page h3 { color: white; font-size: 17px; margin: 0 0 8px; }
            #page p { margin: 0 0 10px; }
            #page table { border-collapse: collapse; width: 100%; }
            #page td, #page th { border-bottom: 1px solid var(--line); padding: 6px 10px; text-align: left; }
            #page [data-step] { transition: color 200ms ease, border-color 200ms ease, fill 200ms ease, stroke 200ms ease; }
            #page .lit, #page .lit * { color: var(--ink) !important; border-color: var(--ink) !important; }
            #page svg .lit, #page svg .lit * { stroke: var(--ink); }
            #page svg text.lit, #page svg .lit text, #page svg .lit tspan { fill: var(--ink); stroke: none; }
            #panel.still, #panel.still * { animation: none !important; transition: none !important; }
            @media (prefers-reduced-motion: reduce) { #page > * { animation-name: morse-fade; } #panel { transform: none !important; } }
            @keyframes morse-fade { from { opacity: 0; } }
            </style></head>
            <body><div id="panel"><div id="title"></div><div id="loading"><i></i><i></i><i></i></div>
            <div id="page"></div></div></body></html>
            """
    }

    /// Nothing loads: no scripts, frames, fetches, fonts or images, but inline styles and
    /// `data:` images.
    static let csp =
        "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src 'none'; "
        + "script-src 'none'; connect-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'"

    /// Morse's functions, in its own script world: the sanitizer (`PageSanitizer`), then
    /// `open`, `show` (cleans what the brain wrote, keeps the parts already shown in place and
    /// adds what's new), `light` (puts the ink on one step) and `leave`.
    static var script: String { shellScript + PageSanitizer.script }

    private static let shellScript =
        "const pageTitleRoom = \(Int(BoardStyle.pageTitleRoom));\n" + #"""
            const panel = document.getElementById("panel");
            const page = document.getElementById("page");
            // Reduced motion: no animation in the page, and SMIL elements are taken out.
            let reduce = false;
            function open(title, reduced) {
              reduce = reduced;
              if (reduced) panel.classList.add("still");
              document.getElementById("title").textContent = title;
              // A forced layout, not a frame callback: the transition starts from the 96% state
              // even where frames are throttled.
              void panel.offsetWidth;
              panel.classList.add("in");
            }
            // A page a little too big is scaled to fit, down to 85%; past that it's cut, as the
            // brain was told.
            function fit() {
              page.style.transform = page.style.width = page.style.height = "";
              const w = page.clientWidth, h = page.clientHeight;
              const s = Math.max(0.85, Math.min(1, w / Math.max(w, page.scrollWidth), h / Math.max(h, page.scrollHeight)));
              if (s < 1) page.style.transform = `scale(${s})`;
              page.style.width = s < 1 ? `${100 / s}%` : "";
              page.style.height = s < 1 ? `calc((100% - ${pageTitleRoom}px) / ${s})` : "";
            }
            function show(html) {
              const t = document.createElement("template");
              t.innerHTML = html;
              clean(t.content);
              const parts = [...t.content.childNodes].filter(n => n.nodeType === 1 || n.textContent.trim());
              if (parts.length) document.getElementById("loading")?.remove();
              const lit = [...page.querySelectorAll(".lit")].map(e => e.dataset.step);
              // Parts already shown stay; the last may have grown, so it's replaced without a fade.
              const kept = Math.max(0, page.childNodes.length - 1);
              while (page.childNodes.length > kept) page.lastChild.remove();
              parts.slice(kept).forEach((p, i) => {
                if (i === 0 && kept > 0 || p.nodeType !== 1) { if (p.nodeType === 1) p.classList.add("kept"); }
                page.appendChild(p);
              });
              for (const s of lit) light(Number(s));
              fit();
            }
            function light(step) {
              for (const e of page.querySelectorAll(".lit")) e.classList.remove("lit");
              for (const e of page.querySelectorAll(`[data-step="${step}"]`)) e.classList.add("lit");
            }
            function leave() { panel.classList.remove("in"); panel.classList.add("out"); }

            """#
}
