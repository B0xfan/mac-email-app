#if TESTHARNESS
import SwiftUI
import AppKit
import WebKit

/// `MailApp --linktest`: a link clicked in an email goes to the default browser (recorded here, nothing opens) and the email page never leaves.
@MainActor
enum LinkTest {
    final class Seen { var urls: [String] = [] }

    static func run() async -> Bool {
        _ = NSApplication.shared
        var ok = true
        func check(_ n: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + n); if !c { ok = false } }
        let plainLinks = ReadingContent.linked("Confirm here:\nhttps://mail.google.com/mail/vf-abc?x=1 thanks").runs.compactMap(\.link)
        check("plain-text email: a web address becomes a clickable link", plainLinks == [URL(string: "https://mail.google.com/mail/vf-abc?x=1")!])
        let seen = Seen()
        HTMLMessageView.openLink = { seen.urls.append($0.absoluteString) }
        let (w, h) = WebTest.host(HTMLMessageView(html: "<p id=t>hello</p><a id=l href=\"https://example.invalid/click\">link</a>", blockRemote: true))
        defer { w.close() }
        guard let web = WebTest.findWeb(h) else { check("message view created", false); return false }
        for _ in 0..<60 where web.isLoading || web.url == nil { await WebTest.wait(0.25) }
        await WebTest.wait(0.3)
        _ = try? await web.evaluateJavaScript("document.getElementById('l').click(); 1")
        await WebTest.wait(1.5)
        check("link click: opens in the default browser (got \(seen.urls))", seen.urls == ["https://example.invalid/click"])
        let t = try? await web.evaluateJavaScript("document.getElementById('t') ? 'stayed' : 'left'") as? String
        check("link click: the email stays on screen", t == "stayed")
        let menu = NSMenu()
        for (t, id) in [("Open Link", "WKMenuItemIdentifierOpenLink"), ("Open Link in New Window", "WKMenuItemIdentifierOpenLinkInNewWindow"), ("Copy Link", "WKMenuItemIdentifierCopyLink")] {
            let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.identifier = .init(id); menu.addItem(i)
        }
        MessageWebView.linkItemsToBrowser(menu)
        check("link menu: one visible Open Link, the one that goes to the browser",
              menu.items.filter { !$0.isHidden }.map(\.title) == ["Open Link", "Copy Link"] && menu.items[1].title == "Open Link" && menu.items[0].isHidden)
        return ok
    }
}
#endif
