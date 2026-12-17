/// Why a request can't start: one short line for the pill, and the whole of it when that
/// leaves something out.
struct Refusal {
    let line: String
    let detail: String?

    init(_ line: String, detail: String? = nil) {
        self.line = line
        self.detail = detail
    }
}
