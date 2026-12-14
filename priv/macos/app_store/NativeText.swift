import Foundation

/// The app's own texts, in the language of the page. The page carries them from
/// the gettext catalogs; English stands in until it has loaded.
@MainActor
enum NativeText {
    private static var strings: [String: String] = [:]

    static let script = "document.querySelector('meta[name=native-strings]')?.content"

    /// Returns whether the texts changed.
    static func load(_ json: String) -> Bool {
        guard let decoded = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)),
            decoded != strings
        else { return false }
        strings = decoded
        return true
    }

    static func get(_ key: String, _ english: String) -> String {
        strings[key] ?? english
    }
}
