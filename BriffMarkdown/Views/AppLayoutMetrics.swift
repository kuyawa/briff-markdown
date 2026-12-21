import CoreGraphics

/// Shared horizontal measures for the sidebar and the top-bar lane above it.
enum AppLayoutMetrics {
    /// Wide enough for the complete "Briff Markdown" wordmark, its icon, and the
    /// Open menu in the same sidebar-width top-bar area.
    static let sidebarWidth: CGFloat = 380
    static let windowControlInset: CGFloat = 84
    static let toolbarTrailingInset: CGFloat = 16

    static let sidebarToolbarWidth =
        sidebarWidth - windowControlInset - toolbarTrailingInset
}
