import MorseModels
import SwiftUI

extension ProviderItem {
    private var asset: String? {
        switch self {
        case .api(.openAI): "platform"
        case .api(.other), .local, .onDevice: nil
        case .api(let provider): provider.id
        case .antigravity: "antigravity"
        case .claudeCode: "claude"
        case .chatGPT, .codex: "chatgpt"
        case .fish: "fish"
        case .exa: "exa"
        }
    }

    var icon: Image {
        if let asset, let image = NSImage(named: "provider-" + asset)?.copy() as? NSImage {
            image.size = NSSize(width: 18, height: 18)
            return Image(nsImage: image).renderingMode(.original)
        }
        return Image(systemName: self == .onDevice ? "desktopcomputer" : "server.rack")
    }
}

struct ProviderMark: View {
    let item: ProviderItem
    var size: CGFloat = 24

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        item.icon.resizable().scaledToFit()
            .foregroundStyle(.black.opacity(0.7))
            .padding(size * 0.12)
            .frame(width: size, height: size)
            .background(.white, in: tile)
            .overlay(tile.strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}
