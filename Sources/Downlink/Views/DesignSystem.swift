import SwiftUI

enum DownlinkUI {
    static let cardRadius: CGFloat = 12
}

private struct DownlinkCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: DownlinkUI.cardRadius,
            style: .continuous
        )
        content
            .background(
                shape.fill(
                    Color(nsColor: .controlBackgroundColor)
                        .opacity(colorScheme == .dark ? 0.84 : 1)
                )
            )
            .overlay(
                shape.strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08),
                    lineWidth: 1
                )
            )
    }
}

extension View {
    func downlinkCard() -> some View {
        modifier(DownlinkCardModifier())
    }
}
