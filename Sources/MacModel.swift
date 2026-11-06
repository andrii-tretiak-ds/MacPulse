import Foundation
import IOKit

/// The Mac's marketing name and RAM for the dashboard header, e.g. "MacBook Pro · 24 GB".
enum MacModel {
    static let summary: String = {
        let memory = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
        return "\(name) · \(memory) GB"
    }()

    /// "MacBook Pro (14-inch, Nov 2024)" from the device tree, without the parenthesised detail.
    /// Falls back to "Mac" when the property is missing.
    private static var name: String {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        defer { if entry != 0 { IOObjectRelease(entry) } }
        guard entry != 0,
              let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data else { return "Mac" }
        let full = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
        let short = full.components(separatedBy: " (").first?.trimmingCharacters(in: .whitespaces) ?? ""
        return short.isEmpty ? "Mac" : short
    }
}
