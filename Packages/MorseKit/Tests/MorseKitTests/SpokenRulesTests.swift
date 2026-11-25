import Foundation
import Testing

@testable import MorseCore

/// What the rules make of `text` in a terminal.
private func ruled(_ text: String) -> String {
    TextRules.standard.apply(text, in: .terminal).text
}

@Suite struct SpokenRulesTests {
    @Test(
        "Said flags become flags",
        arguments: [
            ("build it with cargo build dash dash release", "build it with cargo build --release"),
            ("run it with dash dash dry dash run first", "run it with --dry-run first"),
            ("git push dash dash force dash with dash lease", "git push --force-with-lease"),
            ("ls dash L A in the folder", "ls -la in the folder"),
            ("ls dash l. a.", "ls -la"),
            ("git commit dash m fix it", "git commit -m fix it"),
            ("git commit dash a dash m", "git commit -a -m"),
            ("Run git rebase dash I on main.", "Run git rebase -i on main."),
            ("curl dash capital X POST", "curl -X POST"),
            ("tar dash XVF the file", "tar -xvf the file"),
            ("rm dash r f the folder", "rm -rf the folder"),
            ("npm test dash dash watch dash dash coverage", "npm test --watch --coverage"),
        ])
    func flags(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "Numbers right after a code word become digits",
        arguments: [
            ("it's on port eighty eighty", "it's on port 8080"),
            ("open localhost colon five one seven three", "open localhost:5173"),
            ("open localhost five thousand", "open localhost:5000"),
            ("the error is on line forty two", "the error is on line 42"),
            ("bump it to version two point one", "bump it to version 2.1"),
            ("version one point two point three is out", "version 1.2.3 is out"),
            ("kill PID four four one two", "kill PID 4412"),
            ("it returned status two hundred", "it returned status 200"),
            ("exit code one means it failed", "exit code 1 means it failed"),
            ("use port three thousand one", "use port 3001"),
            ("on line twenty, then", "on line 20, then"),
            ("it fails with error four oh four", "it fails with error 404"),
            ("check error code two", "check error code 2"),
        ])
    func numbers(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "HTTP status codes, said the way people say them",
        arguments: [
            ("Return a four oh four and log it.", "Return a 404 and log it."),
            ("Return a four O four here.", "Return a 404 here."),
            ("it throws five hundred error", "it throws 500 error"),
            ("we got a five oh three from the proxy", "we got a 503 from the proxy"),
            ("show the four oh four page", "show the 404 page"),
            ("a two hundred response", "a 200 response"),
        ])
    func httpCodes(heard: String, expected: String) {
        #expect(ruled(heard) == expected)
    }

    @Test(
        "Everyday sentences keep their dashes and numbers, even in a terminal",
        arguments: [
            "Add a dash of salt.",
            "She made a mad dash to the car.",
            "I had to dash. I think I left the oven on.",
            "I had to dash, I think.",
            "I'll be there in five minutes.",
            "It's minus two degrees outside.",
            "We waited in line for twenty minutes.",
            "The ship left port at eight.",
            "Call me at four oh five.",
            "Put it in my four oh one k.",
            "There were five hundred errors in the report.",
            "We got two hundred responses.",
            "One dash two dash three.",
            "Dash it all.",
            "The final dash a bit later.",
            "Take the port of call seriously.",
            "Version control is hard.",
            "line up the boxes",
            "Look at error handling first.",
            "Let me dash a quick note off.",
            "Plan dash B is fine.",
            "Then dash I think we're done.",
            "She made a mad dash I said.",
            "Use the CLI dash API for that.",
            "It hit the same error three times.",
            "Drop me a line one of these days.",
            "status: two people are out sick",
            "The ship left port two days ago.",
            "It's a two hundred page report.",
            "We did three hundred code reviews.",
        ])
    func everydayEnglish(text: String) {
        #expect(ruled(text) == text)
    }

    @Test(
        "Spoken numbers read as digits and pairs, or as a whole with hundred or thousand",
        arguments: [
            (["eighty", "eighty"], "8080"), (["five", "one", "seven", "three"], "5173"),
            (["four", "oh", "four"], "404"),
            (["forty", "two"], "42"), (["four", "forty", "three"], "443"), (["five", "thousand"], "5000"),
            (["eight", "thousand", "eighty"], "8080"), (["two", "hundred", "one"], "201"), (["zero"], "0"),
            (["oh", "four"], nil), (["one", "one", "hundred"], nil), (["five", "minutes"], nil),
        ] as [([String], String?)])
    func digits(words: [String], expected: String?) {
        #expect(Numbers.digits(words) == expected)
    }
}
