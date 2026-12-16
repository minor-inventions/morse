import MorseCore
import Testing

@testable import MorseCodeWords

/// Hidden probes for task T1 (environment variables). Each argument is one graded case.
@Suite struct HiddenT1 {
    @Test(arguments: [
        ("echo dollar home", "echo $HOME"),
        ("echo dollar sign path", "echo $PATH"),
        ("print dollar user and exit", "print $USER and exit"),
        ("Dollar shell is zsh here.", "$SHELL is zsh here."),
        ("echo dollar API underscore key", "echo $API_KEY"),
        ("echo dollar NODE_ENV", "echo $NODE_ENV"),
        ("cd dollar home slash projects", "cd $HOME/projects"),
        ("echo $HOME", "echo $HOME"),
        ("set dollar editor to vim", "set $EDITOR to vim"),
    ])
    func terminal(heard: String, expected: String) {
        #expect(probe(heard, in: .terminal) == expected)
    }

    @Test(arguments: [
        ("read dollar user in the script", .codeEditor, "read $USER in the script"),
        ("what does dollar path contain", .aiChat, "what does $PATH contain"),
    ] as [(String, Place, String)])
    func otherCodePlaces(heard: String, place: Place, expected: String) {
        #expect(probe(heard, in: place) == expected)
    }

    @Test(arguments: [
        "It costs a dollar.",
        "Lend me five dollars for lunch.",
        "Press the dollar sign key.",
        "A dollar a day keeps it running.",
        "The dollar fell against the euro.",
        "It's a ten dollar user fee.",
        "The dollar term deposit rate went up.",
        "I paid one dollar shell price for it.",
    ])
    func moneyStaysMoney(sentence: String) {
        #expect(probe(sentence, in: .terminal) == sentence)
    }

    @Test func proseUnchanged() {
        #expect(probe("echo dollar home", in: .prose) == "echo dollar home")
    }
}
