// cat scripts/live-test/FieldReading.swift scripts/test-field-reading/main.swift | swift -
let draft = "private draft"
for result in ["private test draft", "replacement", draft, draft + " test", "test " + draft] {
    precondition(verifiedAddition(before: draft, now: result) == nil)
}
let missing = fieldReading(secure: false, length: 0, value: nil)
precondition(verifiedAddition(before: missing, now: draft) == nil)
precondition(verifiedAddition(before: "", now: missing) == nil)
precondition(verifiedAddition(before: "", now: "test") == "test")

func forbidden() -> String? { fatalError("Read a secure field") }
precondition(fieldReading(secure: true, length: nil, value: forbidden()) == nil)
let empty = fieldReading(secure: true, length: 0, value: forbidden())
let masked = fieldReading(secure: true, length: 3, value: forbidden())
precondition(verifiedAddition(before: empty, now: masked) == "•••")
