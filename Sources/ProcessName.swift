/// Shortens process names for the dashboard: "<App> Helper (<Type>)" becomes "<App> · <Type>",
/// e.g. "Google Chrome Helper (Renderer)" → "Chrome · Renderer".
enum ProcessName {
    /// Vendor prefixes dropped from helper names to save space.
    private static let vendorPrefixes = ["Google "]

    static func display(_ raw: String) -> String {
        guard raw.hasSuffix(")"), let marker = raw.range(of: " Helper (", options: .backwards) else { return raw }
        var app = String(raw[..<marker.lowerBound])
        let kind = raw[marker.upperBound..<raw.index(before: raw.endIndex)]
        guard !app.isEmpty, !kind.isEmpty else { return raw }
        for prefix in vendorPrefixes where app.hasPrefix(prefix) && app.count > prefix.count {
            app.removeFirst(prefix.count)
        }
        return "\(app) · \(kind)"
    }
}
