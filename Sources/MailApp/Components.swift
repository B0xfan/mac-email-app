import SwiftUI
import AppKit
import WebKit
import MailCore

enum BtnKind { case primary, neutral, block, danger, warn }   // warn: amber outline (Clear stored mail)

/// SwiftUI's @State is a macro this toolchain cannot expand, so small mutable view state lives in a Box.
final class Box<T>: ObservableObject {
    @Published var v: T
    init(_ v: T) { self.v = v }
}

struct MailButtonStyle: ButtonStyle {
    var kind: BtnKind = .neutral
    var small = false
    var compact = false // toolbar-button size (28 pt, 13 pt text)
    func makeBody(configuration: Configuration) -> some View {
        MailButtonBody(configuration: configuration, kind: kind, small: small, compact: compact)
    }
}

struct MailButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: BtnKind
    let small: Bool
    var compact = false
    @Environment(\.isEnabled) private var enabled
    @StateObject private var hover = Box(false)
    var body: some View {
        let h = hover.v || configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: compact ? .medium : .semibold))
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .foregroundStyle(fg)
            .background(RoundedRectangle(cornerRadius: 8).fill(bg(h)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(border, lineWidth: 1))
            .shadow(color: .black.opacity(kind == .primary ? 0 : 0.06), radius: 1, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onHover { hover.v = $0 }
    }
    private var fg: Color {
        if !enabled { return Theme.dis }
        switch kind { case .primary: return Theme.accText; case .block, .danger: return Theme.blk; case .neutral: return Theme.text; case .warn: return Theme.accInk }
    }
    private func bg(_ h: Bool) -> Color {
        switch kind {
        case .primary: return h ? Theme.accPress : Theme.acc
        default: return h && enabled ? Theme.hovCard : Theme.card
        }
    }
    private var border: Color {
        switch kind { case .primary: return Theme.acc; case .block, .danger: return Theme.blk; case .neutral: return Theme.sub; case .warn: return Theme.accInk }
    }
}

struct LinkButtonStyle: ButtonStyle {
    var purple = false
    func makeBody(configuration: Configuration) -> some View { LinkButtonBody(configuration: configuration, purple: purple) }
}
struct LinkButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let purple: Bool
    @StateObject private var hover = Box(false)
    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).underline()
            .foregroundStyle(purple ? Theme.blk : Theme.acc)
            .padding(.horizontal, 8).frame(minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 8).fill(hover.v ? Theme.hovCard : .clear))
            .onHover { hover.v = $0 }
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var enabled = true
    let action: () -> Void
    @StateObject private var hover = Box(false)
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .regular))
                .foregroundStyle(enabled ? Theme.text : Theme.dis)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(hover.v && enabled ? Theme.hovSide : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled)
        .onHover { hover.v = $0 }
        .tip(label).accessibilityLabel(label)
    }
}

/// Hover tip through the Mac's own tooltip layer (an AppKit view behind the control): SwiftUI's `.help` did not show on the main toolbar.
struct TipView: NSViewRepresentable {
    let text: String
    final class V: NSView { override func hitTest(_ p: NSPoint) -> NSView? { nil } }   // never steals clicks
    func makeNSView(context: Context) -> V { let v = V(); v.toolTip = text; return v }
    func updateNSView(_ v: V, context: Context) { if v.toolTip != text { v.toolTip = text } }
}
extension View { func tip(_ text: String) -> some View { background(TipView(text: text)) } }

struct Avatar: View {
    let text: String
    var size: CGFloat = 40
    var email: String? = nil   // given: show the Contacts photo or company icon when there is one (only while "Sender pictures" is on)
    var web = true             // false (flagged sender, Spam): never look the sender's website up
    @ObservedObject private var pics = SenderPictures.shared
    @ObservedObject private var settings = AppSettings.shared
    var body: some View {
        let on = settings.senderPictures && !SnapshotMode.on ? email : nil   // drawn test screens never go online
        let pic = on.flatMap { pics.picture(for: $0, web: web) }
        ZStack {
            if let p = pic, p.icon {
                // a small icon stays its own size, centered on white; it is never stretched
                Circle().fill(Color.white)
                Image(nsImage: p.image).resizable().interpolation(.high).frame(width: min(CGFloat(p.px), size * 0.62), height: min(CGFloat(p.px), size * 0.62) * p.image.size.height / max(p.image.size.width, 1))
                Circle().stroke(Theme.line, lineWidth: 1)
            } else if let p = pic {
                Image(nsImage: p.image).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else {
                Text(text).font(.system(size: size * 0.35, weight: .semibold)).foregroundStyle(Theme.accInk)
                    .frame(width: size, height: size).background(Circle().fill(Theme.accSoft))
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
        .task(id: "\(on ?? "")|\(web)") { if let e = on { await pics.load(e, web: web) } }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(padding)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
    }
}

// MARK: - HTML message view (scripts off, remote loads blocked)

struct HTMLMessageView: NSViewRepresentable {
    let html: String
    let blockRemote: Bool

    static let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#
    nonisolated(unsafe) static var compiled: WKContentRuleList?
    /// Where a clicked link goes: the default browser. The link test swaps it to record instead.
    nonisolated(unsafe) static var openLink: (URL) -> Void = { NSWorkspace.shared.open($0) }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = false
        cfg.websiteDataStore = .nonPersistent()
        let wv = MessageWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator   // links open in a new window (the page's base target): that window is the browser
        wv.setValue(false, forKey: "drawsBackground")
        context.coordinator.view = wv
        context.coordinator.blockRemote = blockRemote
        context.coordinator.html = HTMLSafety.page(html, allowRemote: !blockRemote)
        context.coordinator.load()
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        let page = HTMLSafety.page(html, allowRemote: !blockRemote)
        if context.coordinator.html != page || context.coordinator.blockRemote != blockRemote {
            context.coordinator.html = page; context.coordinator.blockRemote = blockRemote
            context.coordinator.load()
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        weak var view: WKWebView?
        var html = ""
        var blockRemote = true
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // forms stay inert as before: the browser would get a plain address without what was filled in
            if action.navigationType != .formSubmitted, let u = action.request.url, ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") { HTMLMessageView.openLink(u) }
            return nil
        }
        func load() {
            guard let v = view else { return }
            let go = { [self] in v.loadHTMLString(html, baseURL: nil) }
            v.configuration.userContentController.removeAllContentRuleLists()
            if !blockRemote { go(); return }
            if let c = HTMLMessageView.compiled { v.configuration.userContentController.add(c); go(); return }
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "block-remote", encodedContentRuleList: HTMLMessageView.rules) { list, _ in
                DispatchQueue.main.async {
                    if let list { HTMLMessageView.compiled = list; v.configuration.userContentController.add(list) }
                    go()
                }
            }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let u = action.request.url {
                if ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") { HTMLMessageView.openLink(u) }
                decisionHandler(.cancel); return
            }
            if action.targetFrame?.isMainFrame == true, let s = action.request.url?.scheme, s != "about" { decisionHandler(.cancel); return }
            decisionHandler(.allow)
        }
    }
}

/// The email view's right-click menu: "Open Link" would load the page inside the email, so it is hidden and the
/// new-window item, which the coordinator sends to the browser, takes its name.
final class MessageWebView: WKWebView {
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        Self.linkItemsToBrowser(menu)
    }
    static func linkItemsToBrowser(_ menu: NSMenu) {
        func item(_ id: String) -> NSMenuItem? { menu.items.first { $0.identifier?.rawValue == id } }
        guard let open = item("WKMenuItemIdentifierOpenLink"), let newWindow = item("WKMenuItemIdentifierOpenLinkInNewWindow") else { return }
        newWindow.title = open.title
        open.isHidden = true
    }
}

// MARK: - Rich compose editor

@MainActor final class EditorController: ObservableObject {
    weak var web: WKWebView?
    func run(_ js: String) { web?.evaluateJavaScript(js, completionHandler: nil) }
    func bold() { run("document.execCommand('bold')") }
    func italic() { run("document.execCommand('italic')") }
    func underline() { run("document.execCommand('underline')") }
    func bullets() { run("document.execCommand('insertUnorderedList')") }
    func link(_ url: String) {
        let esc = url.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        run("document.execCommand('createLink', false, '\(esc)')")
    }
    func text() async -> String {
        guard let web else { return "" }
        return await withCheckedContinuation { c in
            web.evaluateJavaScript("document.getElementById('ed').innerText") { r, _ in c.resume(returning: (r as? String) ?? "") }
        }
    }
    /// The text once the page has loaded (an empty writing area reads ""); nil before that, or with no page.
    func loadedText() async -> String? {
        guard let web else { return nil }
        return await withCheckedContinuation { c in
            web.evaluateJavaScript("document.getElementById('ed').innerText") { r, _ in c.resume(returning: r as? String) }
        }
    }
    /// Replaces everything in the writing area the way typing would, so Command-Z undoes it.
    func insertHTML(_ html: String) {
        guard let d = try? JSONEncoder().encode(html), let lit = String(data: d, encoding: .utf8) else { return }
        run("var e=document.getElementById('ed');e.focus();document.execCommand('selectAll');document.execCommand('insertHTML',false,\(lit))")
    }
    /// Puts text in where the caret is (the top line when the caret is outside the writing area), so Command-Z undoes it.
    func insertAtCaret(_ html: String) {
        guard let d = try? JSONEncoder().encode(html), let lit = String(data: d, encoding: .utf8) else { return }
        run("var e=document.getElementById('ed'),s=getSelection(),r=s.rangeCount&&e.contains(s.getRangeAt(0).startContainer)?s.getRangeAt(0).cloneRange():null;e.focus();if(!r){r=document.createRange();r.setStart(e.firstChild||e,0);r.collapse(true)}s.removeAllRanges();s.addRange(r);document.execCommand('insertHTML',false,\(lit))")
    }
    func html() async -> String {
        guard let web else { return "" }
        return await withCheckedContinuation { c in
            web.evaluateJavaScript("document.getElementById('ed').innerHTML") { r, _ in c.resume(returning: (r as? String) ?? "") }
        }
    }
    func focus() { run("var e=document.getElementById('ed');e.focus();var r=document.createRange();r.setStart(e.firstChild||e,0);r.collapse(true);var s=getSelection();s.removeAllRanges();s.addRange(r)") }   // caret on the top line, above the signature
}

struct EditorView: NSViewRepresentable {
    @ObservedObject var controller: EditorController
    let initialHTML: String
    let placeholder: String

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.setValue(false, forKey: "drawsBackground")
        wv.navigationDelegate = context.coordinator
        controller.web = wv
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:;">
        <style>html,body{margin:0;height:100%;background:transparent}
        body{font:14px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;color:CanvasText}
        #ed{min-height:100%;outline:none;padding:12px 4px;box-sizing:border-box}
        #ed:empty:before{content:attr(data-ph);opacity:.55}
        a{color:#0e6b73}@media(prefers-color-scheme:dark){a{color:#5cc8d0}}</style></head><body><div id="ed" contenteditable="true" data-ph="\(placeholder)">\(initialHTML)</div></body></html>
        """
        wv.loadHTMLString(page, baseURL: nil)
        return wv
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
    func makeCoordinator() -> Coord { Coord() }
    final class Coord: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated { decisionHandler(.cancel) } else { decisionHandler(.allow) }
        }
    }
}

/// A scroll view that renders flat during headless snapshots (ImageRenderer cannot draw scroll views).
struct MaybeScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if SnapshotMode.on { VStack(spacing: 0) { content; Spacer(minLength: 0) } }
        else { ScrollView { content } }
    }
}
enum SnapshotMode { nonisolated(unsafe) static var on = false; nonisolated(unsafe) static var barRow: String?; nonisolated(unsafe) static var swipeDX: [String: CGFloat] = [:] }   // swipeDX: drawn screens show a row part-way through a slide   // barRow: drawn-screen tests show the hover buttons on this row

/// The tags under the search bar: what Mail understood from the typed words. Clicking a tag removes it and searches again.
struct SearchChips: View {
    var store: MailStore
    let read: PlainSearch.Result
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(read.chips) { c in
                    Button { store.search = PlainSearch.removing(c, from: store.typedSearch ?? store.search); Task { if store.search.isEmpty { await store.select(.inbox) } else { await store.runSearch() } } } label: {
                        HStack(spacing: 4) { Text(c.label); Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                            .font(Theme.small.weight(.semibold)).foregroundStyle(Theme.text)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(Capsule().fill(Theme.selStrong)).overlay(Capsule().stroke(Theme.acc, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain).help("Remove \u{201C}\(c.label)\u{201D} from this search")
                    .accessibilityLabel("\(c.label). Remove from this search")
                }
                Text(read.understood ? "Audrey Mail understood this" : "Audrey Mail searched for these words.").font(Theme.small).foregroundStyle(Theme.sub).fixedSize()
            }
        }
    }
}

/// The list's rows. Lazy, so a row (and the "more" row at the bottom) is only made when it scrolls near the screen; flat in headless snapshots.
struct ListStack<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder var content: Content
    var body: some View {
        if SnapshotMode.on { VStack(spacing: spacing) { content } } else { LazyVStack(spacing: spacing) { content } }
    }
}

/// The end of a long list: asks for the next page by itself when it scrolls into view (`page` changes with every page, so it asks again
/// while it stays in view). The button stays as a fallback.
struct MoreRow: View {
    let loading: Bool
    let page: String?
    let resetKey: String        // a new value (another Smart tab) gives the row its pages back
    let auto: () async -> Void  // spends one of the few pages allowed per user action
    let manual: () async -> Void
    let reset: () -> Void
    var body: some View {
        Button(loading ? "Loading..." : "Show older emails") { Task { await manual() } }
            .buttonStyle(LinkButtonStyle()).disabled(loading).padding(12)
            .task(id: (page ?? "") + resetKey) { await auto() }
            .onChange(of: resetKey) { _, _ in reset() }
            .onDisappear { reset() }   // scrolled away: the next time it comes into view it may load again
    }
}

/// The address an email came to ("to john@dateline.app"): each extra address in its own color, teal for the main one; `small` is the inbox row's pill ("dateline.app").
struct AddressTag: View {
    let email: String
    var color = 0          // index into Theme.extraTags
    var main = false
    var small = false
    var body: some View {
        let c = Theme.extraTags[color % Theme.extraTags.count]
        if small {
            Text(email).font(.system(size: 10.5, weight: .bold)).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 7).padding(.vertical, 1)
                .background(Capsule().fill(c.soft)).foregroundStyle(c.ink).accessibilityHidden(true)
        } else {
            Text(email).font(Theme.small.weight(.semibold)).foregroundStyle(main ? Theme.acc : c.ink).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                .padding(.horizontal, 7).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 5).fill(main ? Theme.hovBg : c.soft))
        }
    }
}

struct RadioRow: View {
    let label: String
    var tag: String? = nil
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(on ? Theme.acc : Theme.sub, lineWidth: 2).frame(width: 20, height: 20)
                    if on { Circle().fill(Theme.acc).frame(width: 10, height: 10) }
                }
                Text(label).font(Theme.body).foregroundStyle(Theme.text)
                if let tag {
                    Text(tag).font(Theme.label).foregroundStyle(Theme.accInk)
                        .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Theme.accSoft))
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

enum Fmt {
    static func short(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return d.formatted(date: .omitted, time: .shortened) }
        if c.isDateInYesterday(d) { return "Yesterday" }
        if let days = c.dateComponents([.day], from: d, to: Date()).day, days < 7 { return d.formatted(.dateTime.weekday(.abbreviated)) }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }
    static func long(_ d: Date) -> String {
        let c = Calendar.current
        let t = d.formatted(date: .omitted, time: .shortened)
        if c.isDateInToday(d) { return "Today, \(t)" }
        if c.isDateInYesterday(d) { return "Yesterday, \(t)" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}
