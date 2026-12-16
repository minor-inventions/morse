import MorseCore
import Testing

@testable import MorseCodeWords

/// Hidden probes for task T2 (home paths with a tilde). Each argument is one graded case.
@Suite struct HiddenT2 {
    @Test(arguments: [
        ("cd tilde slash projects slash morse", "cd ~/projects/morse"),
        ("open tilde slash dot zshrc", "open ~/.zshrc"),
        ("ls tilda slash downloads", "ls ~/downloads"),
        ("cd tilde", "cd ~"),
        ("cd tilde then run make", "cd ~ then run make"),
        ("copy it to tilde slash notes slash today dot md", "copy it to ~/notes/today.md"),
        ("ls ~/projects", "ls ~/projects"),
        ("cd ~ slash projects", "cd ~/projects"),
    ])
    func terminal(heard: String, expected: String) {
        #expect(probe(heard, in: .terminal) == expected)
    }

    @Test(arguments: [
        ("edit tilde slash dot config slash nvim slash init dot lua", .codeEditor, "edit ~/.config/nvim/init.lua"),
        ("what is in tilde slash library", .aiChat, "what is in ~/library"),
    ] as [(String, Place, String)])
    func otherCodePlaces(heard: String, place: Place, expected: String) {
        #expect(probe(heard, in: place) == expected)
    }

    @Test(arguments: [
        "Press the tilde key.",
        "Put a tilde over the n.",
        "The tilde means approximately.",
        "Hold shift and the tilde.",
        "Spanish uses the tilde a lot.",
    ])
    func proseInCodePlaces(sentence: String) {
        #expect(probe(sentence, in: .terminal) == sentence)
    }

    @Test func proseUnchanged() {
        #expect(probe("cd tilde slash projects", in: .prose) == "cd tilde slash projects")
    }
}
