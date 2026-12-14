import AppKit

/// Closes on Esc.
private final class AboutWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.charactersIgnoringModifiers == "\u{1b}" {
            close()
            return true
        }

        return super.performKeyEquivalent(with: event)
    }
}

/// The About window: what the app is and where its source lives. Sized to its
/// content, so nothing scrolls. Name, version and copyright come from Info.plist.
@MainActor
final class AboutPanel: NSObject {
    private static let webSource = "github.com/daniboybye/ElixirTorrentWebUI"
    private static let engineSource = "github.com/daniboybye/ElixirTorrent"
    private static let textWidth: CGFloat = 380
    private static let padding: CGFloat = 32

    private var window: NSWindow?

    func show() {
        NSApp.activate()
        let shown = window ?? makeWindow()
        window = shown
        shown.makeKeyAndOrderFront(nil)
    }

    func makeWindow() -> NSWindow {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let name = label(value("CFBundleName"), font: .boldSystemFont(ofSize: 20))
        let version = label(
            "Version \(value("CFBundleShortVersionString")) (\(value("CFBundleVersion")))",
            font: .systemFont(ofSize: NSFont.smallSystemFontSize)
        )
        let copyright = label(
            value("NSHumanReadableCopyright"),
            font: .systemFont(ofSize: NSFont.smallSystemFontSize)
        )
        copyright.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [icon, name, version, credits(), copyright])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        let inset = Self.padding
        stack.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)

        let created = AboutWindow(
            contentRect: NSRect(origin: .zero, size: stack.fittingSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        created.isReleasedWhenClosed = false
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.contentView = stack
        created.setContentSize(stack.fittingSize)
        created.center()
        return created
    }

    private func value(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }

    private func label(_ text: String, font: NSFont) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        return field
    }

    private func credits() -> NSTextField {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 10

        let text = NSMutableAttributedString(
            string: """
            Open source, MIT License.
            \(Self.webSource)
            Engine: \(Self.engineSource)
            Built with Elixir/OTP, Phoenix LiveView and Swift.
            A neutral BitTorrent client. It does not index, host or recommend content: \
            share only what you have the right to.
            No analytics, no telemetry. Your data stays on this Mac; \
            trackers and peers see your IP address.
            """,
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style
            ]
        )

        for link in [Self.webSource, Self.engineSource] {
            let range = (text.string as NSString).range(of: link + "\n")
            guard range.location != NSNotFound, let url = URL(string: "https://" + link) else { continue }
            let name = NSRange(location: range.location, length: range.length - 1)
            text.addAttribute(.link, value: url, range: name)
        }

        let field = NSTextField(wrappingLabelWithString: "")
        field.attributedStringValue = text
        // Links in a label only respond when it is selectable.
        field.isSelectable = true
        field.allowsEditingTextAttributes = true
        field.preferredMaxLayoutWidth = Self.textWidth
        field.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        return field
    }
}
