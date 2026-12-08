import SwiftUI

/// Big centered state used for first use and no connection (design frames E1 and E4).
struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    let action: (label: String, run: () -> Void)?
    let footnote: String?

    var body: some View {
        VStack(spacing: 14) {
            Circle().fill(Color.accentColor.opacity(0.12)).frame(width: 120, height: 120)
                .overlay { Image(systemName: symbol).font(.system(size: 48)).foregroundStyle(Color.accentColor) }
                .accessibilityHidden(true)
            Text(title).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center)
            Text(message).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let action {
                Button(action.label, action: action.run).buttonStyle(.glassProminent).controlSize(.large).padding(.top, 8)
            }
            if let footnote { Text(footnote).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
