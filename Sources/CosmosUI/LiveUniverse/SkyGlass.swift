import SwiftUI

extension View {
    /// A floating panel over the sky. Real glass where macOS has it.
    @ViewBuilder func skyGlass(cornerRadius: Double = 18) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(.black.opacity(0.38)), in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius))
                .overlay { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.white.opacity(0.12)) }
        }
    }
}
