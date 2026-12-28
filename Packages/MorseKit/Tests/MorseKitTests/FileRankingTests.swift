import Foundation
import Testing

@testable import MorseSearch

@Suite struct FileRankingTests {
    private func row(_ name: String, kind: String = "file", modified: Double = 0) -> FileRow {
        FileRow(id: "/Docs/" + name, kind: kind, modified: modified, size: 1, used: 0, isPhoto: false)
    }

    @Test("Any order of files ranks by score, then newest, then path")
    func order() {
        let rows = (0..<200).map { row("\($0).md", modified: Double($0 % 7)) }
        var random = SystemRandomNumberGenerator()
        for limit in [1, 30, 199, 500] {
            let scored = rows.map { ($0, Float(Int.random(in: 0..<4, using: &random))) }
            let expected = scored.sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                if $0.0.date != $1.0.date { return $0.0.date > $1.0.date }
                return $0.0.id < $1.0.id
            }
            var ranking = FileRanking()
            for (row, score) in scored.shuffled() { ranking.set(row, score) }
            #expect(ranking.best(limit) { _ in true }.map(\.id) == expected.prefix(limit).map(\.0.id))
        }
    }

    @Test("Only the files shown are built and checked, and missing ones never hide those behind them")
    func fewItems() {
        let rows = (0..<500).map { row("\($0).md", modified: Double($0)) }
        var ranking = FileRanking()
        for row in rows { ranking.set(row, 1) }
        var checked = 0
        let found = ranking.best(30) { item in
            checked += 1
            return item.modified < 450
        }
        #expect(found.map(\.modified) == (420..<450).reversed().map(Double.init))
        #expect(checked == 80)
    }

    @Test("A new score replaces a file's earlier one, however its accents are stored")
    func replaced() {
        let rows = [row("Caf\u{E9}.md", modified: 1), row("Cafe\u{301}.md", modified: 2)]
        var ranking = FileRanking()
        ranking.set(rows[0], 1)
        ranking.set(rows[1], 2)
        #expect(ranking.score(rows[0].id) == 2)
        #expect(ranking.best(30) { _ in true }.map(\.modified) == [rows[1].modified])
    }

    @Test("Names lose their extension exactly as URL reports it")
    func names() {
        let names = [
            "Plan.md", "Plan", "archive.tar.gz", "v1.2", "a.b c", "trailing.", "..md", "a..md", ".hidden", "a.c++",
            "Café.md", "Cafe\u{301}.md", "a.é", "🎉 party.pdf", "100%20.txt", "a#b?c.md", "a\nb.md",
            String(repeating: "long ", count: 45) + ".md", "a." + String(repeating: "z", count: 80),
        ]
        for row in names.map({ row($0) }) + names.map({ row("dir/" + $0, kind: "folder") }) {
            #expect(row.name == row.item.url.deletingPathExtension().lastPathComponent, "\(row.id)")
        }
    }

    @Test("Plain names split into the same words as folded ones")
    func words() {
        // An accent anywhere takes the Foundation path, which must agree on the rest.
        for text in ["Q3 Report-FINAL_v2", "", "  ", "a\r\nb", "it's 100%", "\u{0}A\u{7F}Z[`{@/:"] {
            #expect(FileQuery.words(text) + ["e"] == FileQuery.words(text + " é"), "\(text)")
        }
        #expect(FileQuery.words("Q3 Report-FINAL_v2") == ["q3", "report", "final", "v2"])
    }
}
