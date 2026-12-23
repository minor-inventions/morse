"""Writes evals/controls.json: made-up screens in Morse's control format and what to press.

Expected is a control's label (checked to be the only one), "label@2" for the second of
several, or None when nothing should be pressed on this Mac's say-so.
"""
import json, pathlib

b, l, t, f, c, r, p, m, s = ("button", "link", "tab", "text field", "checkbox", "radio button", "pop-up button", "menu button", "switch")
SCREENS = {
 "mail": ("Mail", "dev", [(b,"Get Mail"),(b,"New Message"),(b,"Archive"),(b,"Delete"),(b,"Junk"),(b,"Reply"),(b,"Reply All"),(b,"Forward"),(b,"Flag"),(b,"Mute"),(b,"Move to…"),("search field","Search"),(b,"Inbox"),(b,"Drafts"),(b,"Sent"),(b,"Trash"),(b,"Filter"),(b,"Unsubscribe"),(b,"invoice-march.pdf"),(b,None),(b,"Show Details")], [
  ("named","click reply","Reply"),("named","press reply all","Reply All"),("named","hit the forward button","Forward"),("named","open the drafts","Drafts"),
  ("meaning","start a new email","New Message"),("meaning","check for new mail","Get Mail"),("meaning","stop getting these newsletters","Unsubscribe"),("meaning","open the attachment","invoice-march.pdf"),("meaning","mark this as spam","Junk"),
  ("absent","click schedule send",None),("absent","press print",None),("plan","reply saying I'll be there at six",None),("plan","find the email from Dana and archive it",None),("question","who sent this email",None)]),
 "browser": ("Safari", "dev", [(b,"Back"),(b,"Forward"),(b,"Reload"),(b,"Share"),(b,"New Tab"),(b,"Tab Overview"),(f,"Address and Search"),(l,"Home"),(l,"Pricing"),(l,"Docs"),(l,"Blog"),(l,"Sign in"),(b,"Start free trial"),(l,"Compare plans"),(b,"Monthly"),(b,"Yearly"),(b,"Choose Basic"),(b,"Choose Pro"),(b,"Contact sales"),(l,"Privacy"),(l,"Terms"),(b,"Accept all"),(b,"Reject all")], [
  ("named","click pricing","Pricing"),("named","click choose pro","Choose Pro"),("named","press contact sales","Contact sales"),("named","go to the docs","Docs"),
  ("meaning","refresh the page","Reload"),("meaning","go back a page","Back"),("meaning","refuse the cookies","Reject all"),("meaning","log me in","Sign in"),("meaning","show me the annual prices","Yearly"),
  ("absent","click careers",None),("absent","click choose enterprise",None),("plan","sign up for the pro plan with my work email",None),("question","how much is the basic plan",None)]),
 "wifi": ("System Settings", "dev", [("search field","Search"),(b,"Wi-Fi"),(b,"Bluetooth"),(b,"Network"),(b,"Notifications"),(b,"Sound"),(b,"Focus"),(b,"General"),(b,"Appearance"),(b,"Displays"),(b,"Battery"),(s,"Wi-Fi power","on"),(b,"Details…"),(b,"Other…"),(c,"Ask to join networks","off"),(c,"Ask to join hotspots","on"),(b,"Advanced…"),(b,"Help")], [
  ("named","open bluetooth","Bluetooth"),("named","click battery","Battery"),("named","click advanced","Advanced…"),("named","open notifications","Notifications"),
  ("meaning","turn off the wifi","Wi-Fi power"),("meaning","go to the volume settings","Sound"),("meaning","switch to dark mode settings","Appearance"),("meaning","join a hidden network","Other…"),
  ("absent","click printers",None),("absent","open the keyboard settings",None),("plan","turn on dark mode and set the brightness to half",None),("question","how do I forget this network",None)]),
 "files": ("Finder", "dev", [(b,"Back"),(b,"Forward"),(r,"Icons","off"),(r,"List","on"),(r,"Columns","off"),(r,"Gallery","off"),(m,"Group"),(b,"Share"),(b,"Edit Tags"),(m,"Action"),("search field","Search"),(b,"Desktop"),(b,"Documents"),(b,"Downloads"),(b,"AirDrop"),(b,"Name"),(b,"Date Modified"),(b,"Size"),(b,"Kind"),(f,"Report","Report final.docx"),(f,"Budget","Budget 2026.xlsx")], [
  ("named","click downloads","Downloads"),("named","switch to columns","Columns"),("named","click edit tags","Edit Tags"),("named","open airdrop","AirDrop"),
  ("meaning","sort by newest","Date Modified"),("meaning","show these as thumbnails","Icons"),("meaning","put the biggest files first","Size"),
  ("absent","click applications",None),("absent","eject the disk",None),("plan","move the budget to documents",None),("plan","rename the report to final two",None),("question","how big is the budget file",None)]),
 "calendar": ("Calendar", "dev", [(b,"Calendars"),(b,"Inbox"),(b,"Add Event"),(r,"Day","off"),(r,"Week","on"),(r,"Month","off"),(r,"Year","off"),("search field","Search"),(b,"Previous Week"),(b,"Today"),(b,"Next Week"),(b,"Design review, Tuesday 10:00"),(b,"Lunch with Sam, Tuesday 12:30"),(b,"Design review, Thursday 14:00"),(b,"Dentist, Friday 9:00"),(b,"Join"),(b,"Decline"),(b,"Maybe"),(b,"Accept")], [
  ("named","click today","Today"),("named","switch to month","Month"),("named","click decline","Decline"),("named","click join","Join"),
  ("meaning","show me next week","Next Week"),("meaning","open my dentist appointment","Dentist, Friday 9:00"),("meaning","open Thursday's design review","Design review, Thursday 14:00"),("meaning","say yes to the invite","Accept"),
  ("ambiguous","open the design review",None),("absent","click settings",None),("plan","book lunch with Priya on Friday",None),("question","when is the dentist",None)]),
 "shop": ("Google Chrome", "held", [(l,"Shop home"),("search field","Search products"),(l,"Account"),(l,"Basket, 2 items"),(l,"Blue mug"),(b,"Decrease quantity"),(b,"Increase quantity"),(b,"Remove"),(l,"Desk lamp"),(b,"Decrease quantity"),(b,"Increase quantity"),(b,"Remove"),(f,"Promo code"),(b,"Apply"),(c,"Gift wrap","off"),(l,"Continue shopping"),(b,"Checkout"),(b,"Save for later"),(l,"Returns policy")], [
  ("named","click checkout","Checkout"),("named","click continue shopping","Continue shopping"),("named","click save for later","Save for later"),("named","open the returns policy","Returns policy"),
  ("meaning","wrap it as a present","Gift wrap"),("meaning","take me to my profile","Account"),("meaning","keep browsing","Continue shopping"),
  ("ambiguous","click remove",None),("ambiguous","add one more",None),("absent","click track order",None),("absent","click wishlist",None),("plan","apply the code SAVE10",None),("question","what's the total",None)]),
 "editor": ("Visual Studio Code", "held", [(t,"Explorer"),(t,"Search"),(t,"Source Control"),(t,"Run and Debug"),(t,"Extensions"),(b,"New File…"),(b,"New Folder…"),(b,"Refresh Explorer"),(b,"Collapse Folders"),(t,"main.swift"),(t,"README.md"),(b,"Split Editor Right"),(b,"More Actions…"),(t,"Problems"),(t,"Output"),(t,"Terminal"),(b,"Kill Terminal"),(b,"Maximize Panel"),(b,"Close Panel"),(b,"main"),(b,"Sync Changes"),(b,"Notifications")], [
  ("named","open source control","Source Control"),("named","click extensions","Extensions"),("named","click split editor right","Split Editor Right"),("named","open the readme","README.md"),
  ("meaning","show me the errors","Problems"),("meaning","put the editors side by side","Split Editor Right"),("meaning","make a new directory","New Folder…"),("meaning","push my commits","Sync Changes"),("meaning","hide the bottom panel","Close Panel"),
  ("absent","click format document",None),("absent","open package dot json",None),("plan","rename the variable count to total",None),("plan","run the tests and fix the failures",None),("question","what branch am I on",None)]),
 "chat": ("Slack", "held", [(b,"Home"),(b,"DMs"),(b,"Activity"),(b,"Later"),(b,"# general"),(b,"# design"),(b,"# design-reviews"),(b,"# random"),(b,"Priya Shah"),(b,"Priya Raman"),(b,"Sam Lee"),(b,"Threads"),(b,"Add channels"),(b,"Start huddle"),(b,"View members"),(b,"Add reaction"),(b,"Reply in thread"),(b,"Share message"),("text area","Message #design"),(b,"Attach"),(b,"Record video clip"),(b,"Send now")], [
  ("named","open general","# general"),("named","click threads","Threads"),("named","open the design channel","# design"),("named","click reply in thread","Reply in thread"),
  ("meaning","open my chat with Sam","Sam Lee"),("meaning","start a call here","Start huddle"),("meaning","add an emoji to that","Add reaction"),("meaning","who's in this channel","View members"),
  ("ambiguous","open Priya",None),("absent","open the marketing channel",None),("absent","click canvas",None),("plan","tell Sam I'm running late",None),("question","what did Sam say",None)]),
 "save": ("TextEdit", "held", [(f,"Save As","Untitled"),(f,"Tags"),(p,"Where","Documents"),(b,"Show more options"),(p,"File Format","Rich Text Document"),(c,"If no extension is provided, use .rtf","on"),(b,"New Folder"),(b,"Delete"),(b,"Cancel"),(b,"Save")], [
  ("named","click save","Save"),("named","click cancel","Cancel"),("named","press new folder","New Folder"),("named","open the file format menu","File Format"),
  ("meaning","never mind, go back to my document","Cancel"),("meaning","throw this document away","Delete"),("meaning","choose a different folder","Where"),
  ("absent","click print",None),("absent","click don't save",None),("plan","save it to the desktop as notes",None),("question","where will this be saved",None)]),
 "music": ("Music", "held", [(b,"Listen Now"),(b,"Browse"),(b,"Radio"),(b,"Recently Added"),(b,"Artists"),(b,"Albums"),(b,"Songs"),(b,"Shuffle","off"),(b,"Previous"),(b,"Pause"),(b,"Next"),(b,"Repeat","off"),("slider","Volume","60"),(b,"Lyrics"),(b,"Playing Next"),(b,"Favorite"),(b,None),(b,"More")], [
  ("named","click radio","Radio"),("named","open albums","Albums"),("named","turn on shuffle","Shuffle"),("named","show the lyrics","Lyrics"),
  ("meaning","skip this song","Next"),("meaning","stop the music","Pause"),("meaning","I love this one, like it","Favorite"),("meaning","show me the queue","Playing Next"),("meaning","play that last song again","Previous"),
  ("absent","click podcasts",None),("absent","open the equalizer",None),("plan","make a playlist of my favourite songs",None),("question","who sings this",None)]),
}
out, n = {"about": "Made-up screens and requests: which one control to press, or null for none. Written by research/local-control-picker/make.py. `held` screens weren't looked at while wording the prompt.", "screens": []}, 0
for key, (app, split, controls, cases) in SCREENS.items():
    labels = [x[1] for x in controls]
    def number(label):
        if label is None: return None
        assert labels.count(label) == 1, (key, label)
        return labels.index(label) + 1
    out["screens"].append({"id": key, "app": app, "split": split,
        "controls": [{"role": x[0], **({"label": x[1]} if x[1] else {}), **({"value": x[2]} if len(x) > 2 else {})} for x in controls],
        "cases": [{"kind": k, "say": say, "expect": number(e)} for k, say, e in cases]})
    n += len(cases)
path = pathlib.Path(__file__).resolve().parents[2] / "evals/controls.json"
path.write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n")
kinds = {}
for x in out["screens"]:
    for y in x["cases"]: kinds[y["kind"]] = kinds.get(y["kind"], 0) + 1
print(n, kinds)
