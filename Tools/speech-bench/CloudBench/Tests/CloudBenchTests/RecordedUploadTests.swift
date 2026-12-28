import CloudBench
import Testing

@Suite struct RecordedUploadTests {
    @Test func recordingStopsBeforeKeyLookup() {
        #expect(throws: CloudFailure.self) {
            try Deepgram.benchmarkKey(hasRecordings: true, allowRecordedUpload: false) {
                Issue.record("Unexpected key lookup")
                return "stored-key"
            }
        }
    }

    @Test func syntheticAndExplicitlyAllowedRunsCanLookUpKeys() throws {
        let synthetic = try Deepgram.benchmarkKey(hasRecordings: false, allowRecordedUpload: false) { "fake" }
        let allowed = try Deepgram.benchmarkKey(hasRecordings: true, allowRecordedUpload: true) { "fake" }
        #expect(synthetic == "fake")
        #expect(allowed == "fake")
    }
}
