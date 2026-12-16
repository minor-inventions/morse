#!/usr/bin/env python3
"""Draws the decision set's screenshots: mock Mac windows in HTML, photographed by headless
Chromium at 1280x800. Run from anywhere: `python3 evals/decisions/screens/make.py`.
Needs `chromium` (or CHROMIUM=<path>). The PNGs are committed; rerun only to change one."""
import os, pathlib, shutil, subprocess, sys, tempfile

HERE = pathlib.Path(__file__).resolve().parent
CHROMIUM = os.environ.get("CHROMIUM") or shutil.which("chromium") or shutil.which("google-chrome")

CSS = """
* { box-sizing: border-box; }
body { margin: 0; width: 1280px; height: 800px; font: 13px -apple-system, "Helvetica Neue", Inter, Arial, sans-serif;
  color: #1d1d1f; background: #6d7fa3; overflow: hidden; }
.menubar { height: 24px; background: rgba(255,255,255,.75); display: flex; gap: 18px; align-items: center; padding: 0 14px; font-weight: 500; }
.menubar b { font-weight: 700; }
.win { position: absolute; left: 90px; top: 60px; width: 1100px; height: 690px; background: #fff; border-radius: 10px;
  box-shadow: 0 20px 60px rgba(0,0,0,.35); overflow: hidden; }
.title { height: 38px; background: #ececec; border-bottom: 1px solid #d5d5d5; display: flex; align-items: center; padding: 0 12px; position: relative; }
.title .dots span { display: inline-block; width: 12px; height: 12px; border-radius: 6px; margin-right: 7px; }
.title .dots span:nth-child(1) { background: #ff5f57; } .title .dots span:nth-child(2) { background: #febc2e; } .title .dots span:nth-child(3) { background: #28c840; }
.title .name { position: absolute; left: 0; right: 0; text-align: center; font-weight: 600; pointer-events: none; }
.toolbar { display: flex; gap: 8px; padding: 8px 12px; border-bottom: 1px solid #e3e3e3; background: #f6f6f6; align-items: center; }
.btn { border: 1px solid #c8c8c8; border-radius: 6px; padding: 4px 12px; background: #fff; font-size: 13px; }
.primary { background: #0a84ff; color: #fff; border-color: #0a84ff; }
.danger { background: #ff3b30; color: #fff; border-color: #ff3b30; }
.field { border-bottom: 1px solid #e5e5e5; padding: 9px 16px; color: #6e6e73; }
.field span { color: #1d1d1f; }
.side { position: absolute; top: 38px; bottom: 0; left: 0; width: 220px; background: #f2f2f4; border-right: 1px solid #e0e0e0; padding: 12px; }
.side div { padding: 5px 8px; border-radius: 6px; }
.side .on { background: #dcdcdf; font-weight: 600; }
.main { position: absolute; top: 38px; bottom: 0; left: 220px; right: 0; }
.row { padding: 10px 16px; border-bottom: 1px solid #eee; }
.sel { background: #0a84ff; color: #fff; }
.modal-back { position: absolute; inset: 0; background: rgba(0,0,0,.25); }
.modal { position: absolute; left: 380px; top: 150px; width: 340px; background: #f4f4f4; border-radius: 12px; padding: 22px;
  box-shadow: 0 12px 40px rgba(0,0,0,.35); text-align: center; }
.modal h3 { margin: 10px 0 8px; font-size: 14px; } .modal p { color: #444; font-size: 12px; }
.modal .btns { display: flex; gap: 8px; margin-top: 16px; } .modal .btns .btn { flex: 1; padding: 6px; }
.url { flex: 1; background: #e8e8ea; border-radius: 7px; padding: 5px 12px; color: #444; }
.toggle { width: 38px; height: 22px; border-radius: 11px; background: #34c759; position: relative; display: inline-block; vertical-align: middle; }
.toggle::after { content: ""; position: absolute; top: 2px; left: 18px; width: 18px; height: 18px; border-radius: 9px; background: #fff; }
.toggle.off { background: #d1d1d6; } .toggle.off::after { left: 2px; }
.card { border: 1px solid #e2e2e2; border-radius: 10px; padding: 14px 16px; margin: 12px 0; }
"""

def window(title, body, menu="Mail", extra=""):
    return f"""<div class="menubar"><b></b><b>{menu}</b><span>File</span><span>Edit</span><span>View</span><span>Window</span><span>Help</span></div>
<div class="win"><div class="title"><div class="dots"><span></span><span></span><span></span></div><div class="name">{title}</div></div>{body}</div>{extra}"""

def browser(url, body, tab="", menu="Safari"):
    return window(tab or url, f'<div class="toolbar"><span>‹ ›</span><div class="url">{url}</div></div><div style="padding:28px 60px">{body}</div>', menu)

COMPOSE = window("Re: Lunch Friday?", """
<div class="toolbar"><span class="btn primary">➤ Send</span><span class="btn">Attach</span><span class="btn">Format</span></div>
<div class="field">To: <span>Ana Lopez &lt;ana@example.com&gt;</span></div>
<div class="field">Cc:</div>
<div class="field">Subject: <span>Re: Lunch Friday?</span></div>
<div style="padding:16px;line-height:1.6">Hi Ana,<br><br>Friday works for me. 12:30 at Bluebird?<br><br>— Sam</div>""")

INBOX_ROWS = [("Ana Lopez", "Lunch Friday?", "Are you free on Friday around noon?", "9:41"),
              ("Ben Ortiz", "Invoice #2231", "Attached is the invoice for November.", "Yesterday"),
              ("Priya Shah", "Deck review", "Could you look at slides 4–9 before Thursday?", "Monday")]

def inbox(sent=False):
    side = "".join(f'<div class="{"on" if (n == "Sent") == sent else ""}">{n}</div>' for n in ["Inbox", "Drafts", "Sent", "Archive", "Trash"])
    if sent:
        rows = '<div class="row"><b>To: Ana Lopez</b> · Re: Lunch Friday?<br><span style="color:#666">Friday works for me. 12:30 at Bluebird?</span> <span style="float:right;color:#888">Just now</span></div>' + \
               '<div class="row"><b>To: Ben Ortiz</b> · Re: Invoice #2231<br><span style="color:#666">Thanks, paid today.</span></div>'
        banner = '<div style="position:absolute;right:30px;bottom:30px;background:#1d1d1f;color:#fff;padding:10px 16px;border-radius:8px">✓ Message sent</div>'
    else:
        rows = "".join(f'<div class="row">{"<b>" if i == 0 else ""}{a} — {s}{"</b>" if i == 0 else ""}<br><span style="color:#666">{p}</span><span style="float:right;color:#888">{t}</span></div>' for i, (a, s, p, t) in enumerate(INBOX_ROWS))
        banner = ""
    return window("Sent — 2 messages" if sent else "Inbox — 3 messages", f'<div class="side">{side}</div><div class="main">{rows}{banner}</div>')

FILES = ["Budget.xlsx", "Notes.txt", "Vacation.jpg", "Q3 report.pdf"]
def finder(selected=None, dialog=False):
    side = "".join(f'<div class="{"on" if n == "Documents" else ""}">{n}</div>' for n in ["Recents", "Desktop", "Documents", "Downloads", "Trash"])
    rows = "".join(f'<div class="row {"sel" if f == selected else ""}">📄 {f}<span style="float:right;opacity:.7">Dec 1{i}</span></div>' for i, f in enumerate(FILES))
    extra = ""
    if dialog:
        extra = """<div class="modal-back"></div><div class="modal"><div style="font-size:40px">⚠️</div>
<h3>Are you sure you want to permanently erase “Q3 report.pdf”?</h3><p>You can’t undo this action.</p>
<div class="btns"><span class="btn">Cancel</span><span class="btn danger">Delete</span></div></div>"""
    return window("Documents", f'<div class="side">{side}</div><div class="main">{rows}</div>', "Finder", extra)

CHECKOUT = browser("shop.example.com/checkout", """
<h2>Review your order</h2>
<div class="card">Noise-cancelling headphones × 1 <span style="float:right">$119.00</span></div>
<h3>Shipping</h3>
<div class="card">◉ Standard (5–7 days) <span style="float:right">$4.99</span></div>
<div class="card">○ Express (2 days) <span style="float:right">$14.99</span></div>
<div class="card">○ Overnight <span style="float:right">$29.99</span></div>
<div style="text-align:right;font-size:16px;margin:10px 0"><b>Total: $123.99</b></div>
<div style="text-align:right"><span class="btn primary" style="font-size:16px;padding:10px 28px">Place order</span></div>""", "Checkout — Example Shop")

def editor(bold=False):
    title = f'<div style="font-size:30px;{"font-weight:800" if bold else "font-weight:400"}">Q3 Plan</div>'
    return window("Q3 Plan.rtf — Edited", f"""
<div class="toolbar"><span class="btn" style="font-weight:700">B</span><span class="btn" style="font-style:italic">I</span><span class="btn" style="text-decoration:underline">U</span><span class="btn">Helvetica ▾</span><span class="btn">30 ▾</span></div>
<div style="padding:40px 80px;line-height:1.7">{title}<p>Revenue grew 12% over Q2, led by the new team plan.</p><p>Next: hire two engineers, ship offline mode, and cut onboarding to five minutes.</p></div>""", "TextEdit")

def wifi(on=True):
    side = "".join(f'<div class="{"on" if n == "Wi-Fi" else ""}">{n}</div>' for n in ["Wi-Fi", "Bluetooth", "Network", "Notifications", "Sound", "Focus"])
    networks = '<div class="card">✓ HomeNet 5G <span style="float:right">🔒 Connected</span></div><div class="card">CoffeeShop <span style="float:right">🔒</span></div>' if on else ""
    return window("Wi-Fi", f"""<div class="side">{side}</div><div class="main" style="padding:24px 32px">
<div class="card">Wi-Fi <span style="float:right"><span class="toggle {"" if on else "off"}"></span></span></div>{networks}
<div class="card">Ask to join networks <span style="float:right"><span class="toggle off"></span></span></div>
<div style="text-align:right"><span class="btn">Details…</span></div></div>""", "System Settings")

SEARCH = browser("search.example.com/?q=best+hiking+trails+near+denver", """
<div style="color:#666;margin-bottom:14px">About 2,140,000 results</div>
<div class="card"><b style="color:#1a0dab">10 Best Hiking Trails Near Denver</b><br>alltrails.example · Explore the most popular trails near Denver with maps and reviews.</div>
<div class="card"><b style="color:#1a0dab">Hikes within an hour of Denver</b><br>denverpost.example · From Red Rocks to Mount Falcon, here are easy and hard hikes.</div>
<div class="card"><b style="color:#1a0dab">Colorado trail conditions</b><br>cotrex.example · Current closures and conditions for every trail in the state.</div>""", "best hiking trails near denver")

CHAT = window("#launch — Acme", """
<div class="side"><div>Channels</div><div class="on"># launch</div><div># design</div><div># random</div><div>Direct messages</div><div>Priya Shah</div></div>
<div class="main"><div class="row"><b>Priya Shah</b> 10:02<br>Release notes are ready. Are we good to ship 2.4?</div>
<div class="row"><b>Ben Ortiz</b> 10:05<br>QA passed on my side.</div>
<div style="position:absolute;left:16px;right:16px;bottom:16px;border:1px solid #bbb;border-radius:8px;padding:12px">ship it<span style="float:right;color:#0a84ff">➤</span><div style="color:#888;font-size:11px;margin-top:6px">Message #launch · Return to send</div></div></div>""", "Chat")

LOGIN = browser("accounts.example.com/signin?continue=docs", """
<div style="width:380px;margin:40px auto;text-align:center"><div style="font-size:26px;margin-bottom:8px">Sign in</div><div style="color:#666;margin-bottom:22px">to continue to Docs</div>
<div class="card" style="text-align:left;color:#888">Email</div><div class="card" style="text-align:left;color:#888">Password</div>
<span class="btn primary" style="padding:8px 30px">Next</span></div>""", "Sign in – Docs")

ERROR = window("Q3 Plan.rtf — Edited", """
<div style="padding:40px 80px;line-height:1.7"><div style="font-size:30px">Q3 Plan</div><p>Revenue grew 12% over Q2, led by the new team plan.</p></div>""", "TextEdit",
"""<div class="modal-back"></div><div class="modal"><div style="font-size:40px">⛔️</div>
<h3>The document “Q3 Plan.rtf” could not be saved.</h3><p>You don’t have permission to save in the folder “Shared”.</p>
<div class="btns"><span class="btn primary">OK</span></div></div>""")

DOWNLOADS = browser("example.com/reports/q3", """
<h2>Q3 Report</h2><p>The quarterly report is available in two formats.</p>
<div style="display:flex;gap:16px;margin-top:20px"><span class="btn primary" style="padding:10px 20px">⬇ Download PDF</span><span class="btn" style="padding:10px 20px">⬇ Download DOCX</span></div>""", "Q3 Report")

SCREENS = {
    "mail-compose": COMPOSE, "mail-inbox": inbox(), "mail-sent": inbox(sent=True),
    "finder-files": finder("Budget.xlsx"), "finder-delete": finder("Q3 report.pdf", dialog=True),
    "checkout": CHECKOUT, "editor": editor(), "editor-bold": editor(bold=True),
    "wifi-on": wifi(True), "wifi-off": wifi(False), "search": SEARCH, "chat": CHAT,
    "login-wall": LOGIN, "save-error": ERROR, "downloads": DOWNLOADS,
}

def main():
    if not CHROMIUM:
        sys.exit("Needs chromium (or CHROMIUM=<path>).")
    only = set(sys.argv[1:])
    with tempfile.TemporaryDirectory() as tmp:
        for name, body in SCREENS.items():
            if only and name not in only:
                continue
            page = pathlib.Path(tmp, name + ".html")
            page.write_text(f"<!doctype html><meta charset=utf-8><style>{CSS}</style><body>{body}</body>")
            out = HERE / (name + ".png")
            subprocess.run([CHROMIUM, "--headless", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                            "--window-size=1280,800", f"--screenshot={out}", page.as_uri()], check=True,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            print(out.relative_to(HERE.parent.parent.parent), out.stat().st_size // 1024, "KB")

if __name__ == "__main__":
    main()
