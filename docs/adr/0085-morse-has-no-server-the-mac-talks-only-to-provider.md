---
code: [scripts/network-guard.sh, Packages/MorseKit/Sources/MorseModels, Packages/MorseShared/Sources/MorseModelCore, Packages/MorseShared/Sources/MorseChatGPT, docs/guide.md]
---

# 85. Morse has no server: the Mac talks only to providers the user picked

Every network call goes from the Mac straight to a service the user chose (a cleanup or
assistant provider, a model download, the update feed), with the
user's own key or sign-in, kept in Keychain. There is no Morse server in between, so
nothing anyone says passes through infrastructure we run, and there's no account, bill or
uptime to keep. The trade-off is that people bring their own keys or subscriptions, and
anything that needs a server of ours (sync, shared keys, a hosted model) is out until this
changes. Nothing goes online before the user picks the provider. The privacy list in
`docs/guide.md` names every call and what it sends; `scripts/network-guard.sh` fails a
change that adds network code without updating it. Vendor SDKs stay behind MorseKit
protocols and out of the app (`scripts/guards.sh`, rules 1–3).
