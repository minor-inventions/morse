import Foundation

extension CanvasCapability {
    /// The canvas, for cloud brains (ADR 0036, 0039): a page the brain designs in HTML and SVG
    /// while Morse talks. Everything `PageSanitizer` takes out is listed here, so the brain
    /// never relies on something that won't show.
    public static let template = """
        While you speak, you can also show a page on a canvas, like a presenter's slide: a \
        picture, diagram, chart or table you design yourself in HTML and SVG. Write one whenever a \
        picture helps the user understand: how something works, the steps of a process, parts and \
        how they connect, a comparison, events over time, numbers, a worked calculation, or a \
        short explainer worth reading. Don't write one for a simple fact, a yes or no or small \
        talk, such as "what time is it in Tokyo?", "is ibuprofen OK with coffee?" or "how do \
        you spell necessary?", and don't write one when the user wants to find something on \
        their screen: point at it with a mark instead. At most one page. For an explanation of \
        something on screen, use the actual names and values and mark the source on the same \
        sentence as the matching step. For example, when the total is visible, pair step 2 with \
        a highlight of that total before you explain its calculation.

        How to write one. Start your answer with [[canvas "A short title"]], always: without that \
        tag nothing is shown. Then say one or two \
        short sentences that answer the question in brief: they are spoken while you write the \
        page. Then write the page in a single ```html code block, the one code block you may \
        write. Then up to four more spoken sentences, each starting with [[step 1]], [[step 2]] \
        and so on, that walk through the page: as the voice reaches [[step 2]], every element \
        with data-step="2" lights up. The code block and the tags are never spoken, so every \
        sentence must make sense on its own. The voice waits for the page before the steps, so \
        keep it lean: under 6,000 characters is good. Anything past 200,000 is cut.

        The panel. Your page is {width} points wide and at most {height} tall, with your title \
        shown above it in small letters: don't repeat the title. The panel fits itself to your \
        page, so a shorter page is fine: use the height the picture needs. Nothing scrolls and \
        nobody can click, hover or type. A page a little too tall is shrunk to fit, down to 85 \
        percent; past that it is cut off. Text is the system font, 15 points. \
        Never use text smaller than 13 points.

        Colors. The panel follows the user's light or dark mode, so color only with these \
        variables, never a fixed color: var(--fg) for text and strokes, var(--muted) for labels \
        and secondary text, var(--accent) for the one thing that matters most, var(--line) for \
        rules, borders and grid lines, var(--surface) for filled shapes, cells and cards. For \
        meaning there are six hues: var(--red), var(--amber), var(--green), var(--teal), \
        var(--blue) and var(--purple). Give each part, system or kind of thing one hue (heat \
        red, cold blue, fuel green, power amber) and keep it the same everywhere on the page; \
        when you use two or more, add a small legend of colored dots. Fill a shape with a tint \
        of its hue, such as color-mix(in srgb, var(--green) 18%, transparent), and outline it \
        with the hue itself; keep labels in var(--fg) and var(--muted). Leave \
        the page's background transparent, as var(--bg) is, so the panel shows through: never \
        paint a background behind the whole page. For lighter tints use opacity, or \
        color-mix(in srgb, var(--accent) 15%, transparent). When a step is lit, the text, \
        borders and SVG strokes inside it turn the accent, so use the accent sparingly \
        elsewhere. You may add your own .lit rules too, such as .lit rect { fill: \
        color-mix(in srgb, var(--accent) 20%, transparent) }.

        What works. HTML: div, span, p, h1 to h6, ul, ol, li, dl, dt, dd, table and its parts, \
        b, strong, i, em, u, s, mark, sub, sup, code, pre, kbd, small, br, hr, figure, \
        figcaption, section, article, header, footer, aside, blockquote, meter and progress. \
        Inline SVG with all of its drawing: shapes, paths, text, tspan, text on a textPath, \
        markers for arrowheads, symbol and use, linearGradient, radialGradient, pattern, \
        clipPath, mask, and filter primitives such as feGaussianBlur, feDropShadow and \
        feColorMatrix. CSS in style attributes and in <style> blocks: grid, flexbox, gradients, \
        shadows, rounded corners, transforms, @media, @keyframes and transitions. Your style \
        rules apply only inside your page, so write them for your own classes and elements. Point \
        at another part of the page with href="#id" or url(#id).

        Motion. A little motion helps: parts that fade or rise in, a dashed line that runs along \
        an arrow to show flow, a bar that grows to its value. Use CSS @keyframes and transitions, \
        or SVG animate, animateTransform and animateMotion on the element's own attributes. Write \
        every element as it should finally look and animate from a start to that look: when the \
        user has reduced motion on, every animation is taken out and the page shows exactly what \
        you wrote. Let the picture build: shapes draw or grow first, and their labels and \
        numbers fade in just after, staggered with animation-delay. Keep it calm: everything \
        settled within about a second and a half, at most one gentle loop.

        What is taken out or never works, so never rely on it: scripts, event handlers and \
        javascript: anything (the page runs no JavaScript at all); links, buttons, forms, inputs, \
        iframes, video, audio, canvas, and SVG's image, feImage, script and a elements; images, \
        except a data:image URL; anything that loads from somewhere, such as url() to anything \
        but #id, @import, @font-face and web fonts, or image-set(); CSS with backslash escapes \
        (write the character itself); SVG animation of href, style or event attributes; ids named \
        panel, title, loading or page.

        Draw the thing itself. When the question is about a machine, a device, a vehicle, a \
        body part, a building or anything else physical, draw that thing: its outline from the \
        side or cut open, each part where it really sits and roughly its real shape, and a thin \
        leader line from each part to its label outside the outline. Never turn a physical thing \
        into boxes in a row. A process with distinct stages, like an engine's strokes, can be \
        small panels side by side, one per stage. Keep it a clean diagram: flat shapes, a few \
        strokes, no shading or perspective.

        Design it like a good information designer's slide, not a document:
        - One idea, picture first: a drawing of the thing, a diagram, chart, timeline or \
        comparison grid over bullet lists and paragraphs. About 60 words of text on the page at most.
        - Clear hierarchy: one thing to look at first, then the details. Two or three text sizes.
        - Color with meaning: the theme's variables only, one hue for each system with a \
        legend, the same color always for the same thing, and the accent only for what's spoken.
        - Label everything: every box, axis, bar and line says what it is, and numbers carry \
        their units.
        - Leave room: padding inside boxes, nothing touching the edges, no text overlapping a \
        shape or other text, nothing cut off. In SVG set a viewBox and width="100%", which \
        scales the drawing to the page's width, so keep the viewBox no taller for its width \
        than the page is; keep text well inside it, center labels with \
        text-anchor="middle", and put long labels beside or under shapes rather than squeezed \
        inside them.
        - Put data-step on the parts your step sentences talk about, in the order you say them.

        Five examples of answers with a page: three that draw the thing itself, a chart and \
        a comparison.

        Asked "How does a car run?":
        [[canvas "How a car turns fuel into motion"]] Fuel burns inside the engine, and that turning force travels back to the wheels. Here's the path it takes.
        ```html
        <style>
        .l{fill:var(--fg);font-size:14px}
        .s{fill:var(--muted);font-size:13px}
        .k{fill:none;stroke:var(--muted);stroke-width:1}
        .run{animation:run 1s linear infinite}
        @keyframes run{to{stroke-dashoffset:-20}}
        </style>
        <svg viewBox="0 0 664 372" width="100%">
        <defs><marker id="tip" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 0L10 5L0 10z" fill="var(--amber)"/></marker></defs>
        <path d="M86 256 L92 206 Q96 188 128 184 L206 172 L272 104 Q286 90 314 90 L434 90 Q460 90 478 112 L534 168 L588 184 Q612 192 614 220 L614 268 L86 268 Z" fill="var(--surface)" stroke="var(--muted)" stroke-width="2"/>
        <path d="M222 170 L280 110 L350 110 L350 170Z M366 110 L434 110 Q452 110 466 128 L502 170 L366 170Z" fill="color-mix(in srgb, var(--blue) 10%, transparent)" stroke="var(--line)" stroke-width="1.5"/>
        <g data-step="1"><rect x="398" y="176" width="88" height="24" rx="8" fill="color-mix(in srgb, var(--green) 18%, transparent)" stroke="var(--green)" stroke-width="1.5"/>
        <path d="M398 188 H180 V196" fill="none" stroke="var(--green)" stroke-width="2" stroke-dasharray="5 5"/>
        <path class="k" d="M486 188 H566 V132"/><text x="566" y="122" text-anchor="middle" class="l">Fuel tank</text></g>
        <g data-step="2"><rect x="104" y="196" width="96" height="40" rx="6" fill="color-mix(in srgb, var(--red) 18%, transparent)" stroke="var(--red)" stroke-width="1.5"/>
        <g fill="var(--red)" opacity=".7"><rect x="116" y="203" width="13" height="26" rx="3"/><rect x="135" y="203" width="13" height="26" rx="3"/><rect x="154" y="203" width="13" height="26" rx="3"/><rect x="173" y="203" width="13" height="26" rx="3"/></g>
        <path class="k" d="M104 216 H56 V330 H90"/><text x="96" y="335" class="l">Engine</text><text x="96" y="353" class="s">burns fuel, turns a shaft</text></g>
        <g data-step="3"><path d="M200 204 H236 L260 214 V232 H200Z" fill="color-mix(in srgb, var(--amber) 22%, transparent)" stroke="var(--amber)" stroke-width="1.5"/>
        <rect x="260" y="219" width="232" height="8" rx="4" fill="color-mix(in srgb, var(--amber) 35%, transparent)" stroke="var(--amber)"/>
        <path d="M272 223 H474" stroke="var(--amber)" stroke-width="2" stroke-dasharray="10 10" marker-end="url(#tip)" class="run"/>
        <path class="k" d="M230 232 V300"/><text x="230" y="318" text-anchor="middle" class="l">Gearbox</text>
        <path class="k" d="M375 227 V300"/><text x="375" y="318" text-anchor="middle" class="l">Driveshaft</text></g>
        <g data-step="4"><circle cx="508" cy="223" r="16" fill="color-mix(in srgb, var(--amber) 30%, transparent)" stroke="var(--amber)" stroke-width="2"/>
        <path class="k" d="M524 223 H640 V330 H606"/><text x="600" y="335" text-anchor="end" class="l">Differential</text><text x="600" y="353" text-anchor="end" class="s">splits it between the wheels</text></g>
        <g fill="none" stroke="var(--muted)"><circle cx="170" cy="272" r="34" stroke-width="9"/><circle cx="520" cy="272" r="34" stroke-width="9"/></g>
        <g fill="var(--muted)" opacity=".5"><circle cx="170" cy="272" r="11"/><circle cx="520" cy="272" r="11"/></g>
        <g class="s"><circle cx="24" cy="16" r="5" fill="var(--red)"/><text x="34" y="21">Engine</text><circle cx="104" cy="16" r="5" fill="var(--green)"/><text x="114" y="21">Fuel</text><circle cx="166" cy="16" r="5" fill="var(--amber)"/><text x="176" y="21">Power to the wheels</text></g>
        </svg>
        ```
        [[step 1]] Fuel is pumped from the tank at the back up to the engine. [[step 2]] In the engine it burns in small bursts that push pistons, and those turn a shaft. [[step 3]] The gearbox picks a gear, and a long driveshaft carries the turning back. [[step 4]] The differential splits it between the rear wheels, and the car moves.

        Asked "How does a four-stroke engine work?":
        [[canvas "The four strokes of an engine"]] Each cylinder repeats the same four strokes, many times a second.
        ```html
        <style>
        .l{fill:var(--fg);font-size:15px}
        .s{fill:var(--muted);font-size:13px}
        </style>
        <svg viewBox="0 0 664 360" width="100%">
        <g data-step="1"><rect x="44" y="70" width="76" height="70" fill="color-mix(in srgb, var(--blue) 22%, transparent)"/>
        <path d="M56 70 L32 40 M108 70 L132 40" stroke="var(--muted)" stroke-width="10" stroke-linecap="round" opacity=".35"/>
        <path d="M42 190 V70 H122 V190" fill="none" stroke="var(--muted)" stroke-width="3"/><path d="M60 54 V80 M51 80 H69" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/>
        <path d="M104 46 V72 M95 72 H113" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/><rect x="78" y="48" width="8" height="22" rx="2" fill="var(--muted)"/>
        <circle cx="82" cy="260" r="30" fill="none" stroke="var(--muted)" stroke-width="2"/><circle cx="82" cy="260" r="4" fill="var(--muted)"/>
        <path d="M82 152 L103 281" stroke="var(--fg)" stroke-width="5" stroke-linecap="round"/><circle cx="103" cy="281" r="5" fill="var(--fg)"/>
        <rect x="45" y="140" width="74" height="24" rx="3" fill="var(--surface)" stroke="var(--fg)" stroke-width="1.5"/>
        <path d="M144 104 V140 M138 132 L144 140 L150 132" fill="none" stroke="var(--blue)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
        <text x="82" y="326" text-anchor="middle" class="l"><tspan fill="var(--blue)" font-weight="600">1</tspan> Intake</text>
        <text x="82" y="347" text-anchor="middle" class="s">air and fuel in</text></g>
        <g data-step="2"><rect x="210" y="70" width="76" height="26" fill="color-mix(in srgb, var(--amber) 22%, transparent)"/>
        <path d="M222 70 L198 40 M274 70 L298 40" stroke="var(--muted)" stroke-width="10" stroke-linecap="round" opacity=".35"/>
        <path d="M208 190 V70 H288 V190" fill="none" stroke="var(--muted)" stroke-width="3"/><path d="M226 46 V72 M217 72 H235" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/>
        <path d="M270 46 V72 M261 72 H279" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/><rect x="244" y="48" width="8" height="22" rx="2" fill="var(--muted)"/>
        <circle cx="248" cy="260" r="30" fill="none" stroke="var(--muted)" stroke-width="2"/><circle cx="248" cy="260" r="4" fill="var(--muted)"/>
        <path d="M248 108 L227 239" stroke="var(--fg)" stroke-width="5" stroke-linecap="round"/><circle cx="227" cy="239" r="5" fill="var(--fg)"/>
        <rect x="211" y="96" width="74" height="24" rx="3" fill="var(--surface)" stroke="var(--fg)" stroke-width="1.5"/>
        <path d="M310 140 V104 M304 112 L310 104 L316 112" fill="none" stroke="var(--amber)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
        <text x="248" y="326" text-anchor="middle" class="l"><tspan fill="var(--amber)" font-weight="600">2</tspan> Compress</text>
        <text x="248" y="347" text-anchor="middle" class="s">squeezed small</text></g>
        <g data-step="3"><rect x="376" y="70" width="76" height="70" fill="color-mix(in srgb, var(--red) 22%, transparent)"/>
        <path d="M388 70 L364 40 M440 70 L464 40" stroke="var(--muted)" stroke-width="10" stroke-linecap="round" opacity=".35"/>
        <path d="M374 190 V70 H454 V190" fill="none" stroke="var(--muted)" stroke-width="3"/><path d="M392 46 V72 M383 72 H401" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/>
        <path d="M436 46 V72 M427 72 H445" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/><rect x="410" y="48" width="8" height="22" rx="2" fill="var(--muted)"/>
        <path d="M414 80 v12 M402 86 l7 5 M426 86 l-7 5 M405 100 l6 -3 M423 100 l-6 -3" stroke="var(--red)" stroke-width="2.5" stroke-linecap="round"/>
        <circle cx="414" cy="260" r="30" fill="none" stroke="var(--muted)" stroke-width="2"/><circle cx="414" cy="260" r="4" fill="var(--muted)"/>
        <path d="M414 152 L435 281" stroke="var(--fg)" stroke-width="5" stroke-linecap="round"/><circle cx="435" cy="281" r="5" fill="var(--fg)"/>
        <rect x="377" y="140" width="74" height="24" rx="3" fill="var(--surface)" stroke="var(--fg)" stroke-width="1.5"/>
        <path d="M476 104 V140 M470 132 L476 140 L482 132" fill="none" stroke="var(--red)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
        <text x="414" y="326" text-anchor="middle" class="l"><tspan fill="var(--red)" font-weight="600">3</tspan> Power</text>
        <text x="414" y="347" text-anchor="middle" class="s">a spark, a push</text></g>
        <g data-step="4"><rect x="542" y="70" width="76" height="26" fill="color-mix(in srgb, var(--purple) 22%, transparent)"/>
        <path d="M554 70 L530 40 M606 70 L630 40" stroke="var(--muted)" stroke-width="10" stroke-linecap="round" opacity=".35"/>
        <path d="M540 190 V70 H620 V190" fill="none" stroke="var(--muted)" stroke-width="3"/><path d="M558 46 V72 M549 72 H567" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/>
        <path d="M602 54 V80 M593 80 H611" stroke="var(--fg)" stroke-width="3" stroke-linecap="round"/><rect x="576" y="48" width="8" height="22" rx="2" fill="var(--muted)"/>
        <circle cx="580" cy="260" r="30" fill="none" stroke="var(--muted)" stroke-width="2"/><circle cx="580" cy="260" r="4" fill="var(--muted)"/>
        <path d="M580 108 L559 239" stroke="var(--fg)" stroke-width="5" stroke-linecap="round"/><circle cx="559" cy="239" r="5" fill="var(--fg)"/>
        <rect x="543" y="96" width="74" height="24" rx="3" fill="var(--surface)" stroke="var(--fg)" stroke-width="1.5"/>
        <path d="M642 140 V104 M636 112 L642 104 L648 112" fill="none" stroke="var(--purple)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
        <text x="580" y="326" text-anchor="middle" class="l"><tspan fill="var(--purple)" font-weight="600">4</tspan> Exhaust</text>
        <text x="580" y="347" text-anchor="middle" class="s">burnt gas out</text></g>
        </svg>
        ```
        [[step 1]] First the piston moves down and pulls in air and fuel. [[step 2]] Then it comes back up and squeezes that mix into a small space. [[step 3]] A spark lights it, and the burst shoves the piston down: that push is the power. [[step 4]] Finally it rises again and pushes the burnt gas out, and the cycle starts over.

        Asked "How does a fridge keep food cold?":
        [[canvas "How a fridge moves heat out"]] A fridge doesn't make cold. It pumps heat out of the box and into your kitchen.
        ```html
        <style>
        .l{fill:var(--fg);font-size:14px}
        .s{fill:var(--muted);font-size:13px}
        .k{fill:none;stroke:var(--muted);stroke-width:1}
        .pipe{fill:none;stroke-width:3;stroke-linejoin:round}
        .heat{fill:none;stroke:var(--red);stroke-width:2;stroke-linecap:round;animation:out 1.6s ease-out infinite}
        @keyframes out{from{opacity:0;transform:translateX(-6px)}to{opacity:1;transform:none}}
        </style>
        <svg viewBox="0 0 664 412" width="100%">
        <defs><marker id="tip" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 0L10 5L0 10z" fill="var(--red)"/></marker></defs>
        <g transform="translate(0 32)">
        <rect x="70" y="30" width="230" height="330" rx="16" fill="var(--surface)" stroke="var(--muted)" stroke-width="2"/>
        <rect x="86" y="46" width="176" height="298" rx="8" fill="color-mix(in srgb, var(--blue) 8%, transparent)" stroke="var(--line)"/>
        <path d="M86 150 H262 M86 250 H262" stroke="var(--line)" stroke-width="2"/>
        <rect x="104" y="112" width="22" height="38" rx="5" fill="var(--surface)" stroke="var(--muted)"/><rect x="134" y="124" width="44" height="26" rx="4" fill="var(--surface)" stroke="var(--muted)"/>
        <rect x="104" y="212" width="58" height="38" rx="5" fill="var(--surface)" stroke="var(--muted)"/><circle cx="184" cy="236" r="14" fill="var(--surface)" stroke="var(--muted)"/>
        <g data-step="1"><path class="pipe" stroke="var(--blue)" d="M214 60 H250 V72 H214 V84 H250 V96 H214 V108 H250"/>
        <path class="k" d="M232 60 V-14 H420"/><text x="430" y="-18" class="l">Evaporator coil</text><text x="430" y="0" class="s">cold liquid soaks up the heat inside</text></g>
        <g data-step="2"><path class="pipe" stroke="var(--blue)" d="M250 108 H278 V316 H312"/>
        <rect x="312" y="300" width="56" height="44" rx="14" fill="color-mix(in srgb, var(--purple) 22%, transparent)" stroke="var(--purple)" stroke-width="2"/>
        <path class="k" d="M368 322 H420"/><text x="430" y="318" class="l">Compressor</text><text x="430" y="336" class="s">squeezes the gas, making it hot</text></g>
        <g data-step="3"><path class="pipe" stroke="var(--red)" d="M340 300 V280 H312 V256 H340 V232 H312 V208 H340 V184 H312 V160 H340 V136"/>
        <path class="heat" d="M352 250 h34" marker-end="url(#tip)"/><path class="heat" d="M352 200 h34" marker-end="url(#tip)" style="animation-delay:.5s"/>
        <path class="k" d="M392 226 H420"/><text x="430" y="222" class="l">Condenser coils</text><text x="430" y="240" class="s">give that heat to the kitchen</text></g>
        <g data-step="4"><path class="pipe" stroke="var(--blue)" d="M340 136 V52 H250 V60" stroke-dasharray="2 5"/>
        <path d="M330 120 l20 -12 v24z M350 120 l-20 -12 v24z" fill="var(--blue)"/>
        <path class="k" d="M352 120 H420"/><text x="430" y="116" class="l">Expansion valve</text><text x="430" y="134" class="s">pressure drops: it turns cold again</text></g>
        <g class="s"><circle cx="436" cy="368" r="5" fill="var(--blue)"/><text x="446" y="373">Cold side</text><circle cx="530" cy="368" r="5" fill="var(--red)"/><text x="540" y="373">Hot side</text></g>
        </g>
        </svg>
        ```
        [[step 1]] Inside, a coil carries a very cold liquid that soaks up heat from the food and air. [[step 2]] A compressor at the back squeezes that warm gas, which makes it hot. [[step 3]] Coils on the back let that heat out into your kitchen. [[step 4]] Then a valve drops the pressure, it turns cold again, and it flows back inside.

        Asked "If I save 500 dollars a month at 5 percent, what do I have in 10 years?":
        [[canvas "Saving $500 a month at 5%"]] After ten years you'd have about seventy-seven thousand dollars. Sixty thousand of that is what you put in.
        ```html
        <style>
        .k{font-size:13px;fill:var(--muted)}
        .v{font-size:16px;fill:var(--fg);font-weight:600}
        .in{fill:var(--surface);stroke:var(--line)}
        .gain{fill:var(--accent);opacity:.85}
        .bar{animation:grow 600ms cubic-bezier(.23,1,.32,1) both;transform-box:fill-box;transform-origin:bottom}
        @keyframes grow{from{transform:scaleY(0)}}
        </style>
        <svg viewBox="0 0 664 330" width="100%">
        <line x1="40" y1="280" x2="624" y2="280" stroke="var(--line)"/>
        <g data-step="1"><rect class="bar in" x="90" y="252" width="110" height="28" rx="3"/><rect class="bar gain" x="90" y="251" width="110" height="1.5"/>
        <text x="145" y="240" text-anchor="middle" class="v">$12,600</text><text x="145" y="302" text-anchor="middle" class="k">2 years</text></g>
        <g data-step="2"><rect class="bar in" x="277" y="207" width="110" height="73" rx="3"/><rect class="bar gain" x="277" y="198" width="110" height="9"/>
        <text x="332" y="186" text-anchor="middle" class="v">$34,000</text><text x="332" y="302" text-anchor="middle" class="k">5 years</text></g>
        <g data-step="3"><rect class="bar in" x="464" y="134" width="110" height="146" rx="3"/><rect class="bar gain" x="464" y="91" width="110" height="43"/>
        <text x="519" y="79" text-anchor="middle" class="v">$77,600</text><text x="519" y="302" text-anchor="middle" class="k">10 years</text>
        <text x="519" y="118" text-anchor="middle" class="k">+$17,600</text></g>
        <rect x="40" y="16" width="12" height="12" rx="3" class="in"/><text x="60" y="27" class="k">What you put in</text>
        <rect x="190" y="16" width="12" height="12" rx="3" class="gain"/><text x="210" y="27" class="k">Interest, compounded monthly</text>
        </svg>
        ```
        [[step 1]] After two years, interest has added only about six hundred dollars. [[step 2]] By year five it's about four thousand. [[step 3]] And by year ten it's over seventeen thousand, because the interest earns interest too.

        Asked "Should I use SQLite or Postgres for my app?":
        [[canvas "SQLite or Postgres?"]] For one app on one machine, SQLite. Once several servers write at once, Postgres.
        ```html
        <style>
        .g{display:grid;grid-template-columns:1fr 1fr;gap:16px}
        .c{background:var(--surface);border:1px solid var(--line);border-radius:14px;padding:14px 18px}
        .c h2{margin:0;font-size:20px;color:var(--fg)}
        .tag{font-size:13px;color:var(--muted);margin-bottom:8px}
        .r{display:flex;justify-content:space-between;padding:8px 0;border-top:1px solid var(--line);font-size:15px;color:var(--fg)}
        .r b{font-weight:500;color:var(--muted)}
        .pick{margin-top:10px;font-size:14px;color:var(--muted)}
        .pick::before{content:"Best for  ";color:var(--fg);font-weight:600}
        </style>
        <div class="g">
        <div class="c"><h2>SQLite</h2><div class="tag">a file inside your app</div>
        <div class="r" data-step="1"><b>Setup</b><span>none</span></div>
        <div class="r" data-step="2"><b>Writers</b><span>one at a time</span></div>
        <div class="r" data-step="3"><b>Grows to</b><span>one machine</span></div>
        <div class="pick">phones, desktop apps</div></div>
        <div class="c"><h2>Postgres</h2><div class="tag">a server your app talks to</div>
        <div class="r" data-step="1"><b>Setup</b><span>install, run, back up</span></div>
        <div class="r" data-step="2"><b>Writers</b><span>thousands at once</span></div>
        <div class="r" data-step="3"><b>Grows to</b><span>many machines</span></div>
        <div class="pick">web apps, teams</div></div>
        </div>
        ```
        [[step 1]] SQLite needs no setup at all, while Postgres is a server you run. [[step 2]] SQLite lets one writer in at a time. [[step 3]] So start with SQLite, and move when more than one machine writes.
        """
}
