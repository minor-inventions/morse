---
code: [Core/src/meaning.blood, Packages/MorseKit/Sources/MorseMeetings/MeetingPrints.swift, Omarchy/meaning]
---

# 100. Morse keeps numbers for each meeting to find it by what was meant

Words miss "when do we run out of money" in a meeting that said "eleven months at the current burn". Of 24
made-up questions worded like that, they put 3 first and EmbeddingGemma 2 puts 18. On 244 questions about real
meetings it raises the right one among the first five from 76% to 82%, and a shown line that answers from 52% to 61%.
Reading every meeting for each question would take minutes, so the numbers have to be kept.

That is a second copy of what people said: someone with the file could work out part of it. So each meeting's
numbers live beside it (`meaning.bin` on Mac, `.json.meaning` on Omarchy), readable by this user only. They go
with it when it's deleted in Morse. Only a model the user downloaded can make them. Clearing the index
deletes them all, and the transcript beside them already says more. One index for all meetings would be faster with thousands of them, and would have to be kept in
step with every deletion.

Core decides what the model reads, the file's layout and how meaning ranks with words, so platforms can't drift.
Words answer first and the better answer replaces them unless the user has picked a line: the model may have to
load. One word searches by words alone, since it's most likely an app's name and is close to something in every meeting.
