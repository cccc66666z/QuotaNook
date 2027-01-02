import SwiftUI

struct ProviderBadge: View {
    let name: String
    var providerID: String? = nil
    var size: CGFloat = 42

    private var brandKey: String { (providerID ?? name).lowercased() }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous).fill(badgeColor.opacity(0.16))
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(badgeColor)
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous).stroke(badgeColor.opacity(0.22), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@ icon", name))
    }

    private var symbol: String {
        switch brandKey {
        case let value where value.contains("deepseek"): return "sparkles"
        case let value where value.contains("openai") || value.contains("chatgpt") || value.contains("codex"): return "circle.hexagongrid.fill"
        case let value where value.contains("anthropic") || value.contains("claude"): return "asterisk"
        case let value where value.contains("gemini") || value.contains("google"): return "sparkle"
        case let value where value.contains("openrouter"): return "point.3.connected.trianglepath.dotted"
        case let value where value.contains("siliconflow"): return "waveform.path"
        case let value where value.contains("together"): return "person.3.sequence.fill"
        case let value where value.contains("fireworks"): return "flame.fill"
        case let value where value.contains("groq"): return "bolt.fill"
        case let value where value.contains("mistral"): return "wind"
        case let value where value.contains("cursor"): return "cursorarrow.rays"
        case let value where value.contains("copilot"): return "chevron.left.forwardslash.chevron.right"
        case let value where value.contains("perplexity"): return "globe"
        case let value where value.contains("grok"): return "bolt.circle"
        default: return "key.horizontal.fill"
        }
    }

    private var badgeColor: Color {
        switch brandKey {
        case let value where value.contains("deepseek"): return WalletColors.blue
        case let value where value.contains("openai") || value.contains("chatgpt") || value.contains("codex"): return WalletColors.mint
        case let value where value.contains("anthropic") || value.contains("claude"): return WalletColors.warning
        case let value where value.contains("gemini") || value.contains("google"): return WalletColors.cyan
        case let value where value.contains("openrouter"): return WalletColors.purple
        case let value where value.contains("siliconflow"): return WalletColors.cyan
        case let value where value.contains("together"): return WalletColors.mint
        case let value where value.contains("fireworks"): return WalletColors.warning
        default: return WalletColors.accent
        }
    }
}

func pageTitle(_ title: String) -> some View {
    Text(AppLocalization.string(title)).font(.system(size: 25, weight: .bold)).foregroundStyle(WalletColors.primaryText)
}

struct SpacePicker: View {
    @Binding var space: AccountSpace?

    var body: some View {
        Picker("OpenAI workspace", selection: $space) {
            Text("Choose workspace").tag(nil as AccountSpace?)
            Text("Personal").tag(AccountSpace.personal as AccountSpace?)
            Text("Work").tag(AccountSpace.work as AccountSpace?)
        }.pickerStyle(.menu)
    }
}
