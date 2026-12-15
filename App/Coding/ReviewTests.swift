import MorseCore
import SwiftUI

struct ReviewTests: View {
    let review: CodingReview
    @State private var expanded = false

    var body: some View {
        if let check = review.check {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageTitle(title: review.applied ? "Check the edit" : "Project tests")
                    Text(verbatim: check.command)
                        .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    if let baseline = review.baseline {
                        Text("Before the edit · \(baseline.headline)").foregroundStyle(Look.quiet)
                    }
                    if let report = review.report {
                        results(report)
                    } else if review.work == .tests {
                        Text("Waiting for the command to finish.").foregroundStyle(Look.quiet)
                    } else {
                        Text(
                            review.applied
                                ? "This change hasn’t been tested yet."
                                : "Run once before the edit to catch new failures after it.")
                        Text("Test output stays on this Mac. Only run projects you trust.")
                            .font(Look.callout).foregroundStyle(Look.quiet)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView(
                "No test command", systemImage: "checklist",
                description: Text("Choose a project with a Swift package or a justfile and an installed copy of just."))
        }
    }

    @ViewBuilder
    private func results(_ report: TestReport) -> some View {
        let new = review.baseline.map { report.newFailures(since: $0) } ?? []
        HStack {
            Label {
                Text(report.headline).foregroundStyle(Look.ink)
            } icon: {
                Image(systemName: symbol(report.status)).foregroundStyle(
                    report.status == .failed ? Color.red : Look.ink)
            }
            .font(Look.pageTitle)
            Spacer()
            Button("Read result", systemImage: "speaker.wave.2", action: review.readResult)
                .reviewButton()
                .help("Read the test count and any expected and actual values with this Mac’s voice.")
        }
        let recovered = review.baseline.map { report.recovered(since: $0) } ?? []
        let passing = recovered + report.passingTests.filter { !recovered.contains($0) }
        ForEach(passing, id: \.self) { name in
            Label {
                Text(recovered.contains(name) ? "Now passing · \(name)" : name).foregroundStyle(Look.ink)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .font(Look.bodyStrong)
        }
        let ordered = new + report.failures.filter { !new.contains($0) }
        ForEach(Array(ordered.enumerated()), id: \.offset) { _, failure in
            VStack(alignment: .leading, spacing: 6) {
                if new.contains(failure) {
                    Text("New failure since the edit").font(Look.calloutBold).foregroundStyle(Look.ink)
                }
                Text(verbatim: failure.name).font(Look.bodyStrong).textSelection(.enabled)
                if let comparison = failure.comparison {
                    HStack(spacing: 22) {
                        value("Expected", comparison.expected)
                        value("Got", comparison.actual)
                    }.padding(.vertical, 5)
                } else {
                    Text(verbatim: failure.detail)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let location = failure.location(in: review.files) {
                    Button("Show \(location.file.file.lastPathComponent) at line \(location.line)") {
                        review.show(location.file, line: location.line)
                    }.buttonStyle(.link)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08), in: .rect(cornerRadius: 8))
        }
        if !ordered.isEmpty {
            Button("Add failures to brief") { review.revise(includeFailures: true) }
                .reviewButton()
                .help("Copy up to five diagnostics into the editable brief for review. Send nothing yet.")
        }
        DisclosureGroup("Last 64 KB of output", isExpanded: $expanded) {
            if expanded {
                Text(verbatim: report.output).textSelection(.enabled)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func value(_ caption: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(Look.callout).foregroundStyle(Look.quiet)
            Text(value).font(Look.pageTitle, tabular: true)
        }
    }

    private func symbol(_ status: TestReport.Status) -> String {
        switch status {
        case .passed: "checkmark.circle"
        case .failed: "xmark.circle"
        case .unknown: "questionmark.circle"
        }
    }
}
