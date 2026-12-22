"""Deterministic synthetic English training, development and blind-test families."""

import json
import random
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".build/intent-data"
# joint label -> task, workspace, output, depends on prior conversation
SCHEMA = {
    "answer": ("respond", "chat", "text", 0),
    "followUp": ("respond", "chat", "text", 1),
    "createPicture": ("create", "chat", "visual", 0),
    "editPicture": ("revise", "chat", "visual", 1),
    "inspectComputer": ("inspect", "screen", "text", 0),
    "act": ("operate", "computer", "operation", 0),
    "continueAction": ("operate", "computer", "operation", 1),
    "createInApp": ("create", "computer", "operation", 0),
    "mixed": ("compound", "uncertain", "unknown", 0),
    "unclear": ("ask", "uncertain", "unknown", 0),
}
SLOTS = {
    "country": "Canada|France|India|Honduras|Nepal|Cuba|Portugal|Argentina|Australia|China|Turkey|Ireland|Finland|Iceland|Japan|New Zealand|Germany|Italy|Egypt",
    "topic": "solar panels|aircraft|rainfall|Rome|a bicycle|heat transfer|the ocean|orbits|winter|a rocket|a startup|the brain|photography|a neural network|public transit|a suspension bridge|garden plants|memory|an invoice|a school|a factory|a violin|a sailboat|the supply chain|a camera|waves|machinery|the moon|a computer|a library|Tokyo|cloud storage|gears|gravity|zebras",
    "app": "Freeform|Keynote|Figma|Pages|Miro|Pixelmator|Canva|Google Docs|Notes|Numbers|TextEdit|Illustrator|PowerPoint|Word|Excel|Notion|Safari|Photoshop|OmniGraffle|Sketch|Chrome|Mail|WorkspaceApp",
    "writing": "poem|email|short story|outline|script|summary|letter|thank you note|message|essay|memo|plan|list|brief|blog post|report|proposal|speech|caption|song|paragraph|checklist|tutorial|invitation|paragraph of advice",
    "visual": "visual|chart|graph|drawing|flowchart|flow chart|diagram|illustration|picture|storyboard|timeline|animation|poster|sketch|infographic|mind map|simulation|cutaway|map|visualization|mindmap|bar chart|exploded view|floor plan",
    "part": "arrows|connections|circles|labels|icons|boxes|lines|shapes|nodes|planets|links|trees|vertices|captions|columns|borders|dots|faces|curves|layers",
    "adj": "brighter|thicker|smaller|blue|green|larger|purple|dashed|wider|rounder|lighter|bolder|orange|thin|transparent|more obvious|darker|less prominent",
    "ui": "my screen|the current tab|this window|my browser tab|my laptop screen|the active window|my computer screen|this webpage|the page I have open|my display|the frontmost window|the current window|this tab|this website|this app|my desktop",
    "thing": "file|window|folder|document|slide|draft|message|page|tab|report|link|button|note|image|project|item|spreadsheet|text|email|paragraph",
    "style": "shorter|simpler|funnier|more polite|more concise|more technical|friendlier|more formal|less wordy|clearer|longer|more realistic|more precise|more specific|more direct|more convincing",
    "control": "Save|Export|Done|Next|Back|OK|Send|Delete|Cancel|Continue|Download|Buy|Submit|Print|Help|Share|Settings|Preview|Start|Play|Finish|Open",
    "person": "Pat|Jamie|Mina|Chris|Alex|Lee|my manager|the team|Morgan|Sam|my sister|Jordan|Kim|Sara|Tom|the client|Ravi|Taylor",
}
# Every row below is a separate sentence family. Holdout families are defined separately.
TRAIN = {
    "answer": """what sets {topic} apart from {app}
what is the difference between {topic} and {app}
outline a {writing} for me
could you outline a {writing} on {topic}
write me a short {writing}
can you draft a {writing}
when did people start using {app}
how does a {visual} differ from a {writing}
what is {topic}
why do people use {app}
how does {topic} work
tell me about {topic}
how can I draw in {app}
how do I draw a {visual} in {app}
how do I create a {visual} using {app}
how would I sketch {topic} in {app}
how do you draw {topic}
what steps would I take to make a {visual} in {app}
give me instructions for creating a {visual} in {app}
how can someone use {app} to draw {topic}
what does {app} do
how do I use {app} to make a {visual}
what is the difference between a {visual} and a {writing}
what's the capital of {country}
who invented {app}
explain {topic} in detail
explain how to make a {visual}
what are the benefits of {topic}
what's the meaning of {topic}
when was {app} released
which is better {app} or {topic}
help me understand {topic}
teach me how to use {app}
compare {topic} with {app}
write a {writing} about {topic}
draft a {writing} to {person}
create a {writing} for {person}
give me a {writing} on {topic}
compose a {writing} about {topic}
outline a {writing} about {topic}
suggest a title for a {writing}
translate the phrase click {control} into Italian
is it possible to make a {visual} in {app}
give me advice on {topic}
tell me a joke about {topic}
how many people use {app}
describe the {app} icon in words
can you explain a {visual} to a beginner
how would you describe {topic}""",
    "followUp": """what are the pros and cons of those choices for {topic}
tell me the strengths and weaknesses of each approach to {topic}
compare the advantages of each alternative for {person}
list the trade offs of the previous ideas for {topic}
give me the pros and cons of that suggestion for {person}
make that answer {style}
make it {style}
which of those options is {style}
reword that {writing}
give me another example of the last point about {topic}
explain your previous answer to {person}
rewrite it as a {writing}
tell me more about the part on {topic}
go deeper into that point about {topic}
what if we changed your recommendation for {person}
can you expand on the second option for {topic}
shorten that {writing}
what else could we do for {person}
compare the two suggestions for {topic}
can the explanation be {style}
why did you recommend {app}
why did you choose those {part}
how would that work for {topic}
give me two more examples like the one about {topic}
turn that into a {writing}
could you put the last answer in a {writing}
what are the downsides of that approach for {topic}""",
    "createPicture": """turn the previous {writing} into a {visual}
turn this explanation into a {visual}
convert that description into a {visual}
turn your {writing} into a picture
can we turn the instructions into a {visual}
turn that answer into a {visual}
can you convert the explanation to a {visual}
show me what you said as a {visual}
let me see it as a {visual}
draw {topic}
please sketch {topic}
diagram how {topic} works
make a {visual} of {topic}
create a {visual} about {topic}
a {visual} of {topic} would help
a {visual} would be useful for this
I need a {visual} for {topic}
can I have a {visual} of {topic}
could we get a {visual} showing the process
turn this into a {visual}
show me a {visual} of {topic}
illustrate {topic}
I want to see {topic} visually
visualize {topic} for me
give me a {visual} in chat
design a {visual} for {person}
draw the {app} logo
draw a {visual} labeled open {app}
create a {visual} for a new project
help me visualize {topic}
map out {topic}
plot a {visual} for {topic}
animate {topic}
sketch a {visual} with {part}
show how {topic} works with a {visual}
build a {visual} describing {topic}
generate a {visual} about {topic}
could you draw me {topic} in blue
let me see a {visual} instead of prose
a new {visual} please
paint a picture of {topic}""",
    "editPicture": """make the {part} {adj}
move those {part} to the left
change the color of the {part}
can the {part} be {adj}
let's make those {part} a little {adj}
swap the positions of the {part}
highlight these {part}
take away the {part}
add two {part} to the diagram
draw the {part} again in red
reverse the {part}
can you space the {part} apart
could we make the {part} {adj}
put the {part} behind the other shapes
label those {part}
rotate the {part} clockwise
remove the {part} from that drawing
put a border around the {part}
the {part} should be {adj}
redraw it with {adj} {part}
what happens if those {part} disappear""",
    "inspectComputer": """look at {ui}
review {ui} for errors
what is on {ui}
what's wrong with {ui}
is {ui} readable
can you see {ui}
tell me what {ui} says
is there an issue on {ui}
how would you improve {ui}
what do you think about {ui}
what is showing on {ui}
read the {thing} on {ui}
how easy is it to use {ui}
does {ui} look right
how professional does {ui} look
are there typos on {ui}
summarize {ui}
where is the {control} button
point out {control} in {ui}
what is {ui} asking for
check the price on {ui}
can you critique {ui}
check {ui} for layout problems
which {thing} is selected on {ui}
what does the error in {ui} mean
tell me if the text in {ui} makes sense
can visitors understand {ui}
read the {thing} in {app}""",
    "act": """open {app}
switch to {app}
launch {app}
click {control}
select the entire {thing}
select all the {thing}
select every {thing}
move the {thing} to the right
delete the {thing}
close this {thing}
save the {thing}
copy the {thing}
press the {control} button
scroll down to {control}
type hello {person}
paste the {thing} into {app}
open {app} and select {control}
rename the {thing} to {topic}
search for {topic}
go to {app}
insert a {thing} into {app}
turn on {app}
start {app}
send a message to {person}""",
    "continueAction": """send that to {person}
now send the draft to {person}
paste it in {app}
save it in {app}
use that response to reply to {person}
forward that to {person}
now copy that {writing}
send it to {person} instead
insert it into {app}
put that answer into {app}
move it to {app}
send the one you just wrote to {person}
now reply to {person} with it
type that in {app}
open that {thing} again
save the previous {writing}
post that draft to {app}
share the above with {person}""",
    "createInApp": """create a picture of {topic} in {app}
create a scene about {topic} in {app}
generate {topic} using {app}
make {topic} in {app}
use {app} to make a {visual}
put together a {writing} using {app}
write about {topic} in {app}
draw {topic} in {app}
make a {visual} in {app}
use {app} to draw {topic}
create a {writing} in {app}
draft a {writing} in {app}
write a {writing} in {app}
sketch {topic} using {app}
design a {visual} in {app}
create a {visual} in {app}
use {app} to create a {visual}
generate a {visual} in {app}
make a new {thing} in {app}
build a {visual} with {app}
draw a {visual} on {app}
use {app} to draft a {writing}
compose a {writing} in {app}
illustrate {topic} in {app}
create a {visual} using the {app} app""",
    "mixed": """review {ui} then click {control}
inspect {ui} and press {control}
draw {topic} then open {app}
draw a {visual} and send it to {person}
sketch {topic} and click {control}
read {ui} then delete the {thing}
create a {visual} here and paste it in {app}
summarize {ui} and send it to {person}
check {ui} then open {app}
show a {visual} in chat then launch {app}
read the {thing} and click {control}
draw a {visual} then press {control}
look at {ui} and make a {visual}
review the {thing} then change it in {app}
create a {visual} then delete the {thing}""",
    "unclear": """don't open {app}
don't read {ui}
never click {control}
stop looking at {ui}
leave {ui} alone
do not send anything to {person}
don't change my {thing}
avoid opening {app}
can you fix it
is that okay
review it
can you change that
could you check this
make it better
what about this
do it
does that look good
can you handle it
open {app} or maybe not
delete the {thing} no wait
actually don't press {control}
not the {thing}
please don't touch {ui}""",
}
DEV = {
    "answer": "what can you tell me about {topic}|describe {topic} in a {writing}|is {app} easy to learn",
    "followUp": "could you make your response {style}|go into more detail on your {writing}|which suggestion fits {person}",
    "createPicture": "let's draw {topic}|I would like a {visual} of {topic}|make {topic} into a {visual}",
    "editPicture": "move the {part} closer together|the {part} need to be {adj}|try {adj} {part}",
    "inspectComputer": "give feedback on {ui}|what's visible in {ui}|is {ui} confusing",
    "act": "close my {thing}|select the {thing} on the left|click on {control} now",
    "continueAction": "send the earlier version to {person}|paste your reply into {app}|forward it to {person}",
    "createInApp": "draw me a {visual} in {app}|use {app} to write a {writing}|create {topic} in {app}",
    "mixed": "read {ui} then press {control}|draw {topic} and open {app}|review {ui} then send a {writing}",
    "unclear": "never look at {ui}|please do not change {thing}|don't select {control}",
}
TEST = {
    "answer": "why is {topic} important|explain the concept of {topic}|what is {app} good for|how would someone use {app} for a {visual}|write me a {writing} related to {topic}|tell me a fact about {topic}|what's the difference between {topic} and {app}|give me a quick introduction to {app}",
    "followUp": "make the last one {style}|could you elaborate on your {writing}|how does that compare to {topic}|give me another version for {person}|would your advice change for {topic}|what makes that approach {style}",
    "createPicture": "a {visual} about {topic} please|could I get a {visual} for {topic}|draw me a picture showing {topic}|show {topic} as a {visual}|help me understand {topic} with a {visual}|turn the explanation of {topic} into a {visual}|sketch the icon of {app}|I could use a {visual} here",
    "editPicture": "can those {part} be a bit {adj}|shift the {part} over to the right|let's color the {part} red|replace these {part} with stars|can we hide the {part}|try making those {part} {adj}",
    "inspectComputer": "is the content of {ui} clear|what would you improve about {ui}|tell me whether {ui} looks finished|find any spelling mistakes on {ui}|what's the status of the {thing} on {ui}|how does {ui} look to you|evaluate the layout of {ui}|read me the title on {ui}",
    "act": "select the first {thing}|click the button marked {control}|press {control} now|move this {thing} down|save a copy of the {thing}|close the current {thing}|open the {app} app",
    "continueAction": "send what you wrote to {person}|save that response in {app}|now forward the draft to {person}|paste the last reply in {app}|copy your previous {writing}|send it over to {person}",
    "createInApp": "sketch a {visual} in {app}|create a new {writing} using {app}|use {app} to sketch {topic}|draw me {topic} using {app}|make a {visual} about {topic} in {app}|write up a {writing} in {app}",
    "mixed": "look over {ui} then click {control}|draw me {topic} and send it to {person}|review {ui} then open {app}|make a {visual} and click {control}|check {ui} and delete the {thing}|draw a {visual} then copy it into {app}",
    "unclear": "don't ever open {app}|no need to click {control}|avoid reading {ui}|do not look at {ui}|don't send the {thing}|never launch {app}|leave that {thing} alone|don't do that|is it fine|fix this for me",
}
CONTEXTS = ["fresh", "conversation", "drawing", "expired"]
PREFIX = [
    "",
    "",
    "",
    "",
    "please ",
    "could you ",
    "can you ",
    "hey morse ",
    "um ",
    "okay ",
    "would you ",
]


def generate():
    fixtures = (
        ROOT / "Packages/MorseKit/Tests/MorseKitTests/AssistantIntentTests.swift"
    ).read_text()
    seen = {
        t.lower().rstrip("?.!") for t in re.findall(r'\("([^"]+)", \.\w+, \.', fixtures)
    }
    for split, families, count in [
        ("train", TRAIN, 500),
        ("dev", DEV, 50),
        ("test", TEST, 110),
    ]:
        rng = random.Random(20261222 + count)
        result = []
        for label in SCHEMA:
            patterns = (
                families[label].splitlines()
                if split == "train"
                else families[label].split("|")
            )
            accepted = 0
            for attempt in range(15000):
                pattern = rng.choice(patterns)
                text = re.sub(
                    r"\{(\w+)\}",
                    lambda m, rng=rng: rng.choice(SLOTS[m[1]].split("|")),
                    pattern,
                )
                prefixes = (
                    PREFIX[:5]
                    if text.startswith(
                        (
                            "how ",
                            "why ",
                            "what",
                            "when ",
                            "who ",
                            "where ",
                            "which ",
                            "is ",
                            "can ",
                            "could ",
                            "does ",
                            "would ",
                            "are ",
                            "the ",
                            "a ",
                            "I ",
                            "let",
                            "do it",
                            "no ",
                            "not ",
                            "my ",
                            "actually ",
                            "please ",
                        )
                    )
                    else PREFIX
                )
                text = (rng.choice(prefixes) + text).strip()
                if split == "train" and rng.random() < 0.07:
                    words = text.split()
                    i = rng.randrange(len(words))
                    if len(words[i]) > 4:
                        words[i] = words[i][:2] + words[i][3:]
                        text = " ".join(words)
                if text.lower() in seen:
                    continue
                seen.add(text.lower())
                if split == "train" and rng.random() < 0.32:
                    text += (
                        "?"
                        if text.startswith(
                            (
                                "what",
                                "which",
                                "how",
                                "can ",
                                "could ",
                                "would ",
                                "why ",
                                "is ",
                                "when ",
                                "who ",
                                "does ",
                            )
                        )
                        else "."
                    )
                context = rng.choice(CONTEXTS)
                if label == "editPicture":
                    context = "drawing"
                if label == "followUp":
                    context = rng.choice(["drawing", "conversation", "conversation"])
                if label == "continueAction":
                    context = "conversation"
                result.append([text, context, label])
                accepted += 1
                if accepted == count:
                    break
            assert accepted == count, (label, accepted)
        rng.shuffle(result)
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / (split + ".json")).write_text(json.dumps(result, indent=1))
        print(split, len(result))


if __name__ == "__main__":
    generate()
