/// What the brain wrote, cleaned before the canvas shows it (ADR 0036, 0039). It runs in
/// Morse's own script world, on a parsed copy that never ran, and moves the cleaned nodes
/// into the page, so nothing is parsed twice.
///
/// It keeps only what can't load or run anything: text, tables, lists, inline SVG with its
/// gradients, patterns, clips, masks, filters and text on a path, scoped `<style>` blocks,
/// CSS and SMIL animation, `foreignObject`, and `data:` images. It's one layer of several:
/// even what it misses can't load (the CSP, the block-everything rule) or run (JavaScript is
/// off for page content). `CanvasCapability`'s brief tells the brain exactly this list.
enum PageSanitizer {
    static let script = #"""
        const allowed = new Set(["DIV","SPAN","P","H1","H2","H3","H4","H5","H6","UL","OL","LI","DL","DT","DD",
          "TABLE","THEAD","TBODY","TFOOT","TR","TD","TH","CAPTION","COLGROUP","COL","B","STRONG","I","EM","U","S",
          "MARK","SUB","SUP","CODE","PRE","KBD","BR","HR","SMALL","FIGURE","FIGCAPTION","SECTION","ARTICLE",
          "HEADER","FOOTER","ASIDE","BLOCKQUOTE","METER","PROGRESS","IMG","STYLE",
          "SVG","G","PATH","RECT","CIRCLE","ELLIPSE","LINE","POLYLINE","POLYGON","TEXT","TSPAN","TEXTPATH","DEFS",
          "MARKER","SYMBOL","USE","LINEARGRADIENT","RADIALGRADIENT","STOP","PATTERN","CLIPPATH","MASK","FILTER",
          "FEBLEND","FECOLORMATRIX","FECOMPONENTTRANSFER","FEFUNCR","FEFUNCG","FEFUNCB","FEFUNCA","FECOMPOSITE",
          "FECONVOLVEMATRIX","FEDIFFUSELIGHTING","FEDISPLACEMENTMAP","FEDISTANTLIGHT","FEDROPSHADOW","FEFLOOD",
          "FEGAUSSIANBLUR","FEMERGE","FEMERGENODE","FEMORPHOLOGY","FEOFFSET","FEPOINTLIGHT","FESPECULARLIGHTING",
          "FESPOTLIGHT","FETILE","FETURBULENCE","ANIMATE","ANIMATETRANSFORM","ANIMATEMOTION","MPATH","SET",
          "FOREIGNOBJECT"]);
        // Elements that may point at another part of the page, by #id only.
        const linking = new Set(["TEXTPATH","USE","MPATH","LINEARGRADIENT","RADIALGRADIENT","PATTERN","FILTER"]);
        const moving = new Set(["ANIMATE","ANIMATETRANSFORM","ANIMATEMOTION","SET"]);
        // What SMIL may change: looks and geometry, never a link, a handler or a style.
        const animatable = new Set(["opacity","fill","fill-opacity","stroke","stroke-opacity","stroke-width",
          "stroke-dasharray","stroke-dashoffset","transform","x","y","x1","y1","x2","y2","cx","cy","r","rx","ry",
          "width","height","d","points","offset","stop-color","stop-opacity","font-size","letter-spacing",
          "visibility","display","color","flood-color","flood-opacity","stdDeviation","dx","dy","startOffset",
          "viewBox","fx","fy","pathLength","rotate"]);
        // The shell's own ids and keyframes, which a page must not take over.
        const reserved = new Set(["panel","title","loading","page","grid","frame","cursor"]);
        const fragment = /^#[A-Za-z_][\w.:-]*$/;
        // url(…) only to a part of the page; nothing else that names a place to load from.
        function safeCSS(text) {
          const t = text.toLowerCase();
          if (t.includes("@import") || t.includes("image-set(") || t.includes("src(") || t.includes("expression(")
              || t.includes("javascript:") || t.includes("\\")) return false;
          for (const m of t.matchAll(/url\(\s*(['"]?)(.*?)\1\s*\)/g)) if (!fragment.test(m[2])) return false;
          // A url( the pattern above didn't read, cut or unclosed.
          return (t.match(/url\(/g) || []).length === [...t.matchAll(/url\(\s*(['"]?)(.*?)\1\s*\)/g)].length;
        }
        function plain(value) { return value.replace(/[\u0000- ]/g, "").toLowerCase(); }
        // A style block, parsed by the browser, checked rule by rule, and put back scoped to the
        // page: what it says can only style the brain's own page, never Morse's panel.
        function cleanStyle(text) {
          const sheet = new CSSStyleSheet();
          try { sheet.replaceSync(text); } catch { return ""; }
          const inside = [], outside = [];
          function walk(rules, into) {
            for (const rule of rules) {
              const css = rule.cssText;
              if (!safeCSS(css)) continue;
              if (rule instanceof CSSKeyframesRule) {
                if (!rule.name.toLowerCase().startsWith("morse")) outside.push(css);
              } else if (rule instanceof CSSStyleRule || rule instanceof CSSMediaRule
                  || rule instanceof CSSSupportsRule || (self.CSSContainerRule && rule instanceof CSSContainerRule)
                  || (self.CSSLayerBlockRule && rule instanceof CSSLayerBlockRule)) {
                into.push(css);
              }
            }
          }
          walk(sheet.cssRules, inside);
          return outside.join("\n") + "\n@scope (#page) {\n" + inside.join("\n") + "\n}";
        }
        function clean(node) {
          for (const child of [...node.children]) {
            const tag = child.tagName.toUpperCase();
            if (!allowed.has(tag) || (reduce && moving.has(tag))) { child.remove(); continue; }
            if (tag === "STYLE") {
              const text = cleanStyle(child.textContent);
              for (const a of [...child.attributes]) child.removeAttribute(a.name);
              child.textContent = text;
              continue;
            }
            for (const a of [...child.attributes]) {
              const n = a.name.toLowerCase(), v = a.value, p = plain(v);
              let keep = !n.startsWith("on") && !p.includes("javascript:") && !p.includes("vbscript:");
              if (n === "href" || n === "xlink:href") keep = keep && linking.has(tag) && fragment.test(v.trim());
              else if (n === "src") keep = keep && tag === "IMG" && p.startsWith("data:image/");
              else if (["action","formaction","srcset","ping","background","poster","lowsrc","dynsrc","xmlns:href"].includes(n)) keep = false;
              else if (n === "attributename") keep = keep && animatable.has(v.trim());
              else if (n === "id") keep = keep && !reserved.has(v.trim());
              else if (n === "style") {
                const css = child.style ? child.style.cssText : "";
                if (keep && css && safeCSS(css)) { child.setAttribute("style", css); continue; }
                keep = false;
              }
              else if (p.includes("url(") || v.includes("\\")) keep = keep && safeCSS(v);
              if (!keep) child.removeAttribute(a.name);
            }
            // An animation with nothing to change is dropped, so it can't fall back to a default.
            if (moving.has(tag) && tag !== "ANIMATEMOTION" && !child.hasAttribute("attributeName")) { child.remove(); continue; }
            clean(child);
          }
        }
        """#
}
