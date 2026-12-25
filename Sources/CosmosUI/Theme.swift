import AppKit
import CosmosCore
import SwiftUI

enum Theme {
    /// Deep navy in dark mode; the standard window colour in light mode.
    static let background = dynamic(dark: NSColor(srgbRed: 0.027, green: 0.043, blue: 0.086, alpha: 1), light: .windowBackgroundColor)
    static let panel = dynamic(dark: NSColor(srgbRed: 0.059, green: 0.082, blue: 0.141, alpha: 1), light: .controlBackgroundColor)
    static let accent = dynamic(dark: NSColor(srgbRed: 0.55, green: 0.74, blue: 1, alpha: 1), light: NSColor(srgbRed: 0.1, green: 0.32, blue: 0.7, alpha: 1))

    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
}

extension AppSettings.Appearance {
    var colorScheme: ColorScheme? { self == .dark ? .dark : nil }
}

/// A titled group of rows on a panel.
struct Panel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: .rect(cornerRadius: 10))
    }
}

/// The scrolling page layout used by text-based sections.
struct Page<Content: View>: View {
    let section: AppSection
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(section.summary).foregroundStyle(.secondary)
                }
                content
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}
