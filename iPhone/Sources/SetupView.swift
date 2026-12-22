import MorseDesign
import SwiftUI

struct SetupView: View {
    let setup: PhoneSetup
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if setup.ready == true {
                            Text("Morse can use your apps").font(.title2.weight(.semibold))
                            Text(
                                "If you restart this iPhone, Morse gets ready again the next time you ask for something."
                            )
                            .foregroundStyle(.secondary)
                        } else if setup.pairing {
                            Text("Approve Morse in Settings").font(.title2.weight(.semibold))
                            Text(
                                "Open Settings → Privacy & Security → Developer Mode. Choose Morse, approve it, then come back."
                            )
                            Text("Not there yet? Wait 10 seconds and open Settings again.").foregroundStyle(.secondary)
                        } else if let failure = setup.failure {
                            Text("Setup didn’t finish").font(.title2.weight(.semibold))
                            Text(failure.message)
                            if !failure.detail.isEmpty {
                                Text(failure.detail).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        } else {
                            Text("Let Morse use your apps").font(.title2.weight(.semibold))
                            Text(
                                "Morse taps and types with Apple’s developer tools. Setup downloads them from GitHub (20 MB), and Apple approves them for this iPhone."
                            )
                        }
                        if setup.ready != true, !setup.pairing {
                            Text(
                                "A VPN connects this iPhone to itself while Morse installs the tools, then turns off. It turns off any other VPN, so turn yours back on after."
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 600, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Each screen starts at its top.
                .id([setup.pairing, setup.failure != nil])
                VStack(alignment: .leading, spacing: 16) {
                    if let step = setup.step {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(step).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.6)
                        }
                        .accessibilityElement(children: .combine)
                        Button {
                            setup.stop()
                        } label: {
                            Text("Stop").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button {
                            if setup.ready == true { dismiss() } else { setup.start() }
                        } label: {
                            Text(setup.ready == true ? "Done" : setup.failure == nil ? "Set Up" : "Try Again")
                                .foregroundStyle(MorsePalette.paper(scheme)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(24)
                .frame(maxWidth: 600, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.body)
            .controlSize(.extraLarge)
            .tint(MorsePalette.ink(scheme))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if setup.step == nil, setup.ready != true {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                }
            }
            .interactiveDismissDisabled(setup.step != nil)
        }
    }
}
