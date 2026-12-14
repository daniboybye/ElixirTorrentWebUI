import AppKit

/// The standard About panel, with what the app is and where its source lives.
/// Version and copyright come from Info.plist.
@MainActor
enum AboutPanel {
    private static let webSource = "github.com/daniboybye/ElixirTorrentWebUI"
    private static let engineSource = "github.com/daniboybye/ElixirTorrent"

    static func show() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits()])
    }

    static func credits() -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 8

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style
        ]

        let text = NSMutableAttributedString(
            string: """
            Open source, MIT License.
            \(webSource)
            Engine: \(engineSource)
            Built with Elixir/OTP, Phoenix LiveView and Swift.
            A neutral BitTorrent client. It does not index, host or recommend content: \
            share only what you have the right to.
            No analytics, no telemetry. Your data stays on this Mac; \
            trackers and peers see your IP address.
            """,
            attributes: attributes
        )

        for link in [webSource, engineSource] {
            let range = (text.string as NSString).range(of: link + "\n")
            guard range.location != NSNotFound, let url = URL(string: "https://" + link) else { continue }
            let name = NSRange(location: range.location, length: range.length - 1)
            text.addAttribute(.link, value: url, range: name)
        }

        return text
    }
}
