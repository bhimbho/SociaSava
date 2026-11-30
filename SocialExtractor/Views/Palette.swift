import SwiftUI

/// Warm neutrals behind a terracotta accent (AccentColor). Defined in the asset
/// catalog so each has a dark-mode variant.
extension Color {
    /// The page behind everything.
    static let canvas = Color("Canvas")
    /// Raised surfaces: list rows, notices.
    static let card = Color("Card")
    /// Placeholders and empty tiles.
    static let fill = Color("Fill")
}
