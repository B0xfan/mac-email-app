import SwiftUI
import AppKit
import MailCore

/// Shows the window again when the app is reopened (Finder, Spotlight, Dock) while it is
/// still running with its window closed. SwiftUI does not forward the reopen request to
/// the app delegate, so the request is caught directly.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the main window once it has appeared; opens a fresh window after the last one was closed.
    static var openMainWindow: (() -> Void)?
    var openMainWindow: (() -> Void)? { Self.openMainWindow }
    /// Set by the main window; SwiftUI's openSettings can only be called from a view.
    nonisolated(unsafe) static var openSettings: (() -> Void)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleReopen(_:reply:)),
            forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEReopenApplication))
    }

    @objc func handleReopen(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        showWindow()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The help window is only ever opened by the user: one that the Mac brought back from an earlier session is closed again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if !HelpModel.userOpened { NSApplication.shared.windows.filter { $0.title == "Audrey Mail Help" }.forEach { $0.close() } } }   // only a restored copy: help the user asked for sets userOpened
        MailStore.clearAttachmentTemp(); if !CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) { MailStore.clearShareInbox(); Updater.shared.start() } }   // test and picture modes pass --flags: no updater, no network

    func applicationWillTerminate(_ notification: Notification) {
        MailStore.clearAttachmentTemp()
        MainActor.assumeIsolated { ClaudeAccess.shared.stop() }
        MainActor.assumeIsolated { AppModel.current?.store.flushPendingSendsOnQuit() }
    }

    func showWindow() {
        let app = NSApplication.shared
        if let w = app.windows.first(where: { $0.canBecomeMain && $0.title != "Audrey Mail Help" }) {   // the help window is not the mail window
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
        app.activate(ignoringOtherApps: true)
    }
}

@MainActor
final class AppModel: ObservableObject {
    nonisolated(unsafe) static var current: AppModel?
    let signIn: SignInModel
    let store: MailStore
    init() {
        let s = SignInModel()
        signIn = s
        store = MailStore(auth: s, gmail: GmailClient(auth: s.auth), timingServer: TimingServer(auth: s.auth), cacheURL: MailStore.defaultCacheURL, pendingDir: MailStore.defaultPendingDir,
                         db: Keychain.testMode ? nil : MailDB(url: MailDB.defaultURL))
        AppModel.current = self
    }
}

@main
struct MailApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppModel()

    init() {
        let args = CommandLine.arguments
        setvbuf(stdout, nil, _IOLBF, 0)
        #if TESTHARNESS
        // Every "--" switch is a test or harness run: test mode turns on by itself, so a new switch can never reach the Keychain or the real sign-in file.
        if args.dropFirst().contains(where: { $0.hasPrefix("--") }) { Keychain.testMode = true }
        if args.contains("--selftest") {
            GmailClient.turnPacingOffForTests()
            Task { exit(await SelfTest.run() ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--helpshots"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await HelpShots.run(into: dir) ? 0 : 1) }
        } else if args.contains("--helpshots") {
            print("--helpshots needs a folder to write the pictures into"); exit(2)
        } else if let i = args.firstIndex(of: "--listtest"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await ListTest.run(into: dir) ? 0 : 1) }
        } else if args.contains("--tiptest") {
            Task { @MainActor in exit(await TipTest.run() ? 0 : 1) }
        } else if args.contains("--print-auth-url") {
            do { try SelfTest.printAuthURL(); exit(0) } catch { print("no client file"); exit(1) }
        } else if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(Snapshots.run(into: dir) ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--livetest"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await LiveTest.run(into: dir) ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--droptest"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await DropTest.run(into: dir) ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--polishtest"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await PolishTest.run(into: dir) ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--timingshots"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await TimingShots.run(into: dir) ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--settingsshots"), i + 1 < args.count {
            let dir = args[i + 1]
            Task { @MainActor in exit(await TimingShots.settingsShots(into: dir) ? 0 : 1) }
        } else if args.contains("--linktest") {
            Task { @MainActor in exit(await LinkTest.run() ? 0 : 1) }
        } else if let i = args.firstIndex(of: "--webtest"), i + 1 < args.count {
            let port = args[i + 1]
            Task { @MainActor in exit(await WebTest.run(port: port) ? 0 : 1) }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup("Audrey Mail", id: "main") {
            RootView(app: app)
                .modifier(RegisterOpenWindow())
                .frame(minWidth: 980, minHeight: 620)
                .task { if !Keychain.testMode { await app.signIn.restore() }; AppSettings.shared.applyTheme() }
                .onOpenURL { url in if let id = MailLink.id(from: url) { Task { await app.store.openLinked(id) } } else { Task { await app.store.openIncoming(url) } } }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            HelpCommands()
            CommandGroup(after: .appInfo) { CheckForUpdatesButton() }
            CommandGroup(replacing: .newItem) {
                Button("New Email") { Task { await app.store.newEmailAsked() } }.keyboardShortcut("n")
            }
            CommandGroup(replacing: .printItem) {
                PrintMenuItem(store: app.store)
            }
            CommandMenu("Mailbox") { MailboxMenu(store: app.store) }
            CommandMenu("Message") { MessageMenu(store: app.store) }
            CommandGroup(after: .toolbar) {
                Button(app.store.settings.compactSidebar ? "Show Sidebar" : "Hide Sidebar") { app.store.toggleSidebar() }.keyboardShortcut("s", modifiers: [.control, .command])
                Button("Command Center") { app.store.commandCenterOpen.toggle() }.keyboardShortcut("k")
            }
        }
        Window("Audrey Mail Help", id: "help") {
            HelpView(model: HelpModel.shared)
        }
        .defaultSize(width: 860, height: 600)
        MenuBarExtra(isInserted: Binding(get: { AppSettings.shared.menuBarShow && !Keychain.testMode }, set: { AppSettings.shared.menuBarShow = $0 })) {
            MenuBarContent(store: app.store, settings: AppSettings.shared)
        } label: { MenuBarLabel(store: app.store, settings: AppSettings.shared) }
        Settings {
            SettingsView(app: app) {
                Task { await app.store.select(.blocked) }
                AppDelegate().showWindow()
            }
        }
    }
}

struct RootView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var signIn: SignInModel
    init(app: AppModel) { self.app = app; self.signIn = app.signIn }
    var body: some View {
        switch signIn.state {
        case .checking: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg)
        case .signedOut, .signingIn: SignInView(model: signIn)
        case .signedIn: MailRoot(store: app.store)
        }
    }
}

struct SignInView: View {
    @ObservedObject var model: SignInModel
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "envelope").font(.system(size: 36)).foregroundStyle(Theme.acc)
            Text("Audrey Mail").font(Theme.title)
            Button("Sign in with Google") { Task { await model.signIn() } }
                .buttonStyle(MailButtonStyle(kind: .primary)).disabled(model.state == .signingIn)
            if model.state == .signingIn { Text("Finish signing in in your browser.").foregroundStyle(Theme.sub) }
            if let m = model.message { Text(m).foregroundStyle(Theme.blk).font(Theme.small) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg).foregroundStyle(Theme.text)
    }
}

@MainActor
final class SignInModel: ObservableObject {
    enum State: Equatable { case checking, signedOut, signingIn, signedIn(String?) }
    @Published var state: State = .checking
    @Published var message: String?
    let auth: GoogleAuth
    init(auth: GoogleAuth = GoogleAuth()) { self.auth = auth }

    func restore() async {
        guard state == .checking || state == .signedOut else { return }
        guard let s = await auth.stored() else { state = .signedOut; return }
        do {
            _ = try await auth.validAccessToken()
            state = .signedIn(s.email)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { state = .signedIn(s.email); return }
            message = (error as? LocalizedError)?.errorDescription
            // only a dead sign-in (or a missing client file) signs out; a busy or unreachable Google keeps John signed in, and the next refresh tries again
            if case .signInAgain? = error as? AuthError { state = .signedOut } else if error is MissingClientFile { state = .signedOut } else { state = .signedIn(s.email) }
        }
    }

    func signIn() async {
        state = .signingIn; message = nil
        do {
            let s = try await auth.signIn { url in NSWorkspace.shared.open(url) }
            state = .signedIn(s.email)
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Sign-in did not finish."
            state = .signedOut
        }
    }

    func signOut() async { await auth.signOut(); state = .signedOut }
}

/// File > Print: grey with no email open (its own view, so the menu follows the store).
struct PrintMenuItem: View {
    var store: MailStore
    var body: some View {
        Button("Print...") { if let m = store.openMail { store.startPrint(m) } }.keyboardShortcut("p").disabled(store.openMail == nil)
    }
}

/// The Mailbox menu of the design plan's command map.
struct MailboxMenu: View {
    var store: MailStore
    var body: some View {
        Button("Check for New Email") { Task { await store.refresh(reloadList: true) } }.disabled(store.loading || store.accountEmail.isEmpty)
    }
}

/// The Message menu: the same actions and limits as the list's keys. The keys are named in the titles and not set on the items:
/// a plain key set on a menu item would also fire while typing in a text field.
struct MessageMenu: View {
    var store: MailStore
    @ObservedObject private var settings = AppSettings.shared
    private func key(_ title: String, _ k: String) -> String { settings.shortcuts ? "\(title) (\(k))" : title }
    private func run(_ work: @escaping @MainActor () async -> Void) { Task { await work() } }
    var body: some View {
        let multi = store.compose == nil && store.isMulti
        let mail = store.compose == nil && !multi && !store.selectedIsNewSender ? store.openMail : nil
        let row = mail == nil ? nil : store.openRow
        let inbox = store.mailbox == .inbox
        Group {
            Button(key("Reply", "R")) { if let mail { store.reply(mail) } }.disabled(mail == nil)
            Button("Reply All") { if let mail { store.reply(mail, all: true) } }.disabled(mail == nil)
            Button(key("Forward", "F")) { if let mail { store.forward(mail) } }.disabled(mail == nil)
        }
        Divider()
        Group {
            Button(key("Archive", "A")) { run { if multi { await store.bulkArchive() } else { await store.archiveOpen() } } }.disabled(multi ? !inbox : mail == nil)
            Button(key("Set Aside", "S")) { run { if multi { await store.bulkSetAside() } else if let row { await store.setAside(row) } } }.disabled(!inbox || (row == nil && !multi))
            Button(key("Snooze...", "Z")) { if multi { store.bulkSnooze() } else if let row { store.picker = .snooze([row.id]) } }.disabled(!inbox || (row == nil && !multi))
            Button(key("Pin or Unpin", "P")) { run { if multi { await store.bulkPin() } else if let row { _ = await store.togglePin(row) } } }.disabled(!inbox || (row == nil && !multi))
        }
        Divider()
        Group {
            Button(key("Add to To-Do", "T")) { if multi { store.bulkTodo() } else { store.todoMail = mail } }.disabled(mail == nil && !multi)
            Button(key("Save as Note", "N")) { run { if let mail { await store.saveAsNote(mail) } } }.disabled(mail == nil || store.savingNote)
            Button(multi ? "Mark Read or Unread" : mail?.unread == true ? "Mark as Read" : "Mark as Unread") { run { if multi { await store.bulkToggleRead() } else if let mail { await store.toggleRead(mail) } } }.disabled(mail == nil && !multi)
            Button("Move to Trash (Delete)") { run { if multi { await store.bulkTrash() } else { await store.trashOpen() } } }.disabled(store.mailbox == .snoozed || (mail == nil && !multi))
        }
        Divider()
        let moves = store.compose == nil && !store.isMulti && store.mailbox != .drafts && store.mailbox != .newSenders
        Button("Next Email (Down Arrow)") { run { await store.moveInList(by: 1) } }.disabled(!moves)
        Button("Previous Email (Up Arrow)") { run { await store.moveInList(by: -1) } }.disabled(!moves)
    }
}

struct RegisterOpenWindow: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    func body(content: Content) -> some View {
        content.onAppear { AppDelegate.openMainWindow = { openWindow(id: "main") }; AppDelegate.openSettings = { openSettings() } }
    }
}
