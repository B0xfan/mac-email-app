import SwiftUI
import MailCore

/// A whole email John sends often (approved mockup 2026-12-21). Plain text; kept on this Mac like Quick Replies.
struct MailTemplate: Codable, Equatable {
    var name: String, subject: String, text: String

    /// The body put in at the caret: plain text with its line breaks.
    var html: String { TextTools.plainToHTML(text) }
    /// The template's subject only fills an empty one (a reply keeps its "Re: ...").
    func subject(over current: String) -> String {
        current.trimmingCharacters(in: .whitespaces).isEmpty && !subject.isEmpty ? subject : current
    }
    /// "Save This Email as a Template": what was written, without the signature. Nil when nothing was written.
    static func from(body: String, signature: String, subject: String, name: String) -> MailTemplate? {
        let text = TranslateText.splitSignature(body, signature: signature).text
        guard !text.isEmpty else { return nil }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = subject.trimmingCharacters(in: .whitespaces).isEmpty ? "" : EmailNote.subjectLine(subject)   // a reply's "Re:" is not part of the template
        return MailTemplate(name: n.isEmpty ? (s.isEmpty ? "New template" : s) : n, subject: s, text: text)
    }
}

/// Settings > Writing > Templates: add, edit, remove and drag to reorder, the same way Quick Replies work.
struct TemplatesEditor: View {
    @ObservedObject var settings: AppSettings
    @StateObject private var editing = Box<Int?>(nil)
    @StateObject private var draft = Box(MailTemplate(name: "", subject: "", text: ""))
    var body: some View {
        Card { VStack(alignment: .leading, spacing: 0) {
            if settings.templates.isEmpty { Text("No templates yet.").font(Theme.body).foregroundStyle(Theme.sub).padding(.vertical, 8) }
            ForEach(Array(settings.templates.enumerated()), id: \.offset) { i, t in
                Group {
                    if editing.v == i { form(i) } else { row(i, t) }
                }
                .padding(.vertical, 8).overlay(alignment: .top) { if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) } }
                .contentShape(Rectangle())
                .draggable(String(i))
                .dropDestination(for: String.self) { items, _ in
                    guard editing.v == nil, let from = items.first.flatMap(Int.init), from != i, settings.templates.indices.contains(from) else { return false }
                    let t = settings.templates.remove(at: from); settings.templates.insert(t, at: i); return true
                }
                .contextMenu {
                    if editing.v == nil, i > 0 { Button("Move Up") { settings.templates.swapAt(i, i - 1); editing.v = nil } }
                    if editing.v == nil, i < settings.templates.count - 1 { Button("Move Down") { settings.templates.swapAt(i, i + 1); editing.v = nil } }
                }
            }
            Button("Add a Template") {
                settings.templates.append(MailTemplate(name: "New template", subject: "", text: ""))
                draft.v = settings.templates[settings.templates.count - 1]; editing.v = settings.templates.count - 1
            }
            .buttonStyle(MailButtonStyle(kind: .primary, small: true)).padding(.top, 8).disabled(editing.v != nil)   // one at a time: an open edit is never thrown away
        } }
    }

    private func row(_ i: Int, _ t: MailTemplate) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal").foregroundStyle(Theme.sub).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name).font(Theme.body)
                if !t.subject.isEmpty { Text("Subject: \(t.subject)").font(Theme.small).foregroundStyle(Theme.sub).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button("Edit") { draft.v = t; editing.v = i }.buttonStyle(LinkButtonStyle())
            Button("Remove") { settings.templates.remove(at: i); editing.v = nil }.buttonStyle(LinkButtonStyle())
        }.disabled(editing.v != nil)
    }

    private func form(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            labeled("Name") { TextField("Name", text: $draft.v.name).textFieldStyle(.roundedBorder) }
            labeled("Subject (optional)") { TextField("Subject", text: $draft.v.subject).textFieldStyle(.roundedBorder) }
            labeled("Text") {
                TextEditor(text: $draft.v.text).font(Theme.body).frame(minHeight: 110).scrollContentBackground(.hidden)
                    .padding(4).background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.sub))
                    .accessibilityLabel("Template text")
            }
            HStack(spacing: 12) {
                Button("Save") { save(i) }.buttonStyle(MailButtonStyle(kind: .primary, small: true))
                Button("Cancel") { cancel(i) }.buttonStyle(LinkButtonStyle())
            }
        }
    }

    private func labeled<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(label).font(Theme.small).foregroundStyle(Theme.sub); c() }
    }

    private func save(_ i: Int) {
        guard settings.templates.indices.contains(i) else { editing.v = nil; return }
        var t = draft.v
        t.name = t.name.trimmingCharacters(in: .whitespacesAndNewlines); t.subject = t.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.name.isEmpty && t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { settings.templates.remove(at: i) }
        else { if t.name.isEmpty { t.name = t.subject.isEmpty ? "New template" : t.subject }; settings.templates[i] = t }
        editing.v = nil
    }
    /// Cancel on a just-added, never-filled template takes it away again.
    private func cancel(_ i: Int) {
        if settings.templates.indices.contains(i), settings.templates[i] == MailTemplate(name: "New template", subject: "", text: "") { settings.templates.remove(at: i) }
        editing.v = nil
    }
}
