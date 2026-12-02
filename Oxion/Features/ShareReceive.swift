import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

/// Что пришло из расширения «Поделиться» и ждёт действия в приложении (чат, история, ссылка).
/// Проверяется при каждом открытии OXION; файлы лежат в App Group (Shared/ShareInbox.swift).
@MainActor
@Observable
final class ShareReceiver {
    static let shared = ShareReceiver()

    /// партия, для которой открыт выбор чатов
    var sending: ShareInbox.Batch?
    private var busy = false

    func check(loggedIn: Bool) {
        guard !busy, sending == nil else { return }
        busy = true
        defer { busy = false }
        ShareInbox.cleanup()
        for b in ShareInbox.pending() {
            switch b.action {
            case .openLink:
                let link = b.items.first { $0.kind == .link }?.url ?? b.items.compactMap(\.text).first
                if let s = link, let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), OxBrowser.shared.open(u) {
                    ShareInbox.remove(b.id)
                } else {
                    // не ссылка — бережём в хранилище
                    importToLibrary(b)
                }
                return
            case .story:
                guard loggedIn else { return }
                guard let it = b.items.first, let url = ShareInbox.fileURL(b, it) else { ShareInbox.remove(b.id); continue }
                if it.kind == .image, let img = UIImage(contentsOfFile: url.path) {
                    StoriesStore.shared.shareDraft = StoryPreset(media: .photo(img))
                } else if it.kind == .video {
                    // видео переносим во временную папку приложения: редактору нужен файл, который не исчезнет
                    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
                    try? FileManager.default.moveItem(at: url, to: tmp)
                    StoriesStore.shared.shareDraft = StoryPreset(media: .video(tmp))
                }
                ShareInbox.remove(b.id)
                return
            case .chat:
                guard loggedIn else { return }
                sending = b
                return
            case .library:
                importToLibrary(b)
            }
        }
    }

    /// Положить партию в хранилище OXION (если отправку отменили — ничего не теряется)
    func importToLibrary(_ b: ShareInbox.Batch) {
        var n = 0
        for (i, it) in b.items.enumerated() {
            let c = i == 0 ? b.comment : nil
            if it.kind.isFile, let u = ShareInbox.fileURL(b, it) {
                if (try? OxLibrary.add(kind: it.kind, moving: u, name: it.name ?? u.lastPathComponent, uti: it.uti, comment: c)) != nil { n += 1 }
            } else if it.kind == .link {
                if (try? OxLibrary.add(kind: .link, moving: nil, name: it.name ?? URL(string: it.url ?? "")?.host() ?? "Ссылка", url: it.url, comment: c)) != nil { n += 1 }
            } else if it.kind == .text {
                if (try? OxLibrary.add(kind: .text, moving: nil, name: String((it.text ?? "Заметка").prefix(40)), text: it.text, comment: c)) != nil { n += 1 }
            }
        }
        ShareInbox.remove(b.id)
        if n > 0 {
            OxAlert.show(icon: "tray.and.arrow.down.fill", title: "Сохранено в хранилище OXION",
                         message: "Найти: Профиль → Хранилище OXION")
        }
    }

    /// Чаты выбраны и всё отправлено (или отменено)
    func finishSending(sent: Bool) {
        guard let b = sending else { return }
        if sent { ShareInbox.remove(b.id) } else { importToLibrary(b) }
        sending = nil
        // вдруг есть ещё одна партия
        Task { try? await Task.sleep(for: .milliseconds(600)); check(loggedIn: true) }
    }
}

// MARK: - Отправка в чаты OXION (общая для «Поделиться» и хранилища)

/// Одно вложение для отправки в чат
struct ChatSendItem: Identifiable, Hashable {
    let id = UUID()
    var kind: ShareInbox.Kind
    var file: URL?
    var name: String
    var uti: String?
    var size: Int64?
    var url: String?
    var text: String?

    init(_ it: ShareInbox.Item, batch: ShareInbox.Batch) {
        kind = it.kind; file = ShareInbox.fileURL(batch, it); name = it.name ?? it.kind.title
        uti = it.uti; size = it.size; url = it.url; text = it.text
    }
    init(_ e: OxLibrary.Entry) {
        kind = e.kind; file = OxLibrary.fileURL(e); name = e.name
        uti = e.uti; size = e.size; url = e.url; text = e.text
    }
}

struct ChatSendSheet: View {
    let items: [ChatSendItem]
    var initialComment: String = ""
    var onFinish: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var chats: [ChatItem] = []
    @State private var picked: [Int] = []
    @State private var q = ""
    @State private var comment = ""
    @State private var loading = true
    @State private var loadError: String?
    @State private var sending = false
    @State private var progress = 0
    @State private var didSend = false

    /// MIME-типы документов, которые принимает чат (как на сервере)
    static let docMimes: Set<String> = [
        "application/pdf", "application/msword", "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.ms-excel", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.ms-powerpoint", "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "text/plain", "text/csv", "application/zip", "application/rtf",
    ]

    private var list: [ChatItem] {
        let s = q.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? chats : chats.filter { ($0.peer.name ?? "").localizedCaseInsensitiveContains(s) }
    }
    private var steps: Int { max(1, picked.count * (items.count + (comment.isEmpty ? 0 : 1))) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                preview
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Поиск чатов", text: $q)
                }
                .padding(.horizontal, 16).frame(height: 46)
                .glassEffect(.regular, in: .capsule)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 16) {
                        ForEach(list) { c in cell(c) }
                    }
                    .padding(.bottom, 150)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.horizontal, 16)
            .overlay {
                if loading { ProgressView() }
                else if let loadError { ContentUnavailableView("Чаты не загрузились", systemImage: "wifi.exclamationmark", description: Text(loadError)) }
                else if chats.isEmpty { ContentUnavailableView("Чатов пока нет", systemImage: "bubble.left.and.bubble.right") }
            }
            .safeAreaInset(edge: .bottom) { bottom }
            .navigationTitle("Отправить в чат")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }.disabled(sending)
                }
            }
        }
        .interactiveDismissDisabled(sending)
        .task {
            comment = initialComment
            await loadChats()
        }
        .onDisappear { onFinish(didSend) }
    }

    private var preview: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(items) { it in
                    LibraryThumb(kind: it.kind, file: it.file, title: it.kind == .link ? (URL(string: it.url ?? "")?.host() ?? it.name) : it.name)
                        .frame(width: 74, height: 74)
                }
            }
        }
        .frame(height: 78)
        .padding(.top, 6)
    }

    private var bottom: some View {
        VStack(spacing: 10) {
            TextField("Комментарий", text: $comment, axis: .vertical)
                .lineLimit(1...3)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            Button { Task { await send() } } label: {
                HStack(spacing: 8) {
                    if sending { ProgressView(value: Double(progress), total: Double(steps)).progressViewStyle(.circular).tint(Color.onLime) }
                    Text(picked.isEmpty ? "Выберите чаты" : sending ? "Отправляем…" : "Отправить").font(.headline)
                }
                .foregroundStyle(Color.onLime)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.lime, in: Capsule())
                .opacity(picked.isEmpty ? 0.5 : 1)
            }
            .buttonStyle(.plain)
            .disabled(picked.isEmpty || sending)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(.bar)
    }

    private func cell(_ c: ChatItem) -> some View {
        let on = picked.contains(c.id)
        return Button {
            Haptic.tap(.soft)
            if let i = picked.firstIndex(of: c.id) { picked.remove(at: i) } else { picked.append(c.id) }
        } label: {
            VStack(spacing: 6) {
                Group {
                    if c.peer.group != nil {
                        GroupAvatar(photo: c.peer.photo, title: c.peer.name ?? "?", kind: c.peer.group, size: 66)
                    } else {
                        Avatar(url: API.media(c.peer.photo), name: c.peer.name ?? "?", size: 66)
                    }
                }
                .scaleEffect(on ? 0.86 : 1)
                .overlay { Circle().stroke(Color.lime, lineWidth: 2.5).frame(width: 74, height: 74).opacity(on ? 1 : 0) }
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Image(systemName: "checkmark.circle.fill").font(.title3)
                            .foregroundStyle(Color.onLime, Color.lime)
                            .background(Circle().fill(Color(.systemBackground)).padding(-2))
                            .transition(.scale)
                    }
                }
                .frame(width: 74, height: 74)
                Text(c.peer.name ?? "Чат").font(.caption.weight(.medium)).foregroundStyle(.primary)
                    .lineLimit(2).multilineTextAlignment(.center).frame(height: 32, alignment: .top)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.snappy, value: on)
    }

    private func loadChats() async {
        loading = true
        defer { loading = false }
        do {
            let r: ChatsResponse = try await API.call("/chats")
            chats = r.items.filter { $0.archived != true }
            loadError = nil
        } catch { loadError = error.localizedDescription }
    }

    private func send() async {
        sending = true
        progress = 0
        var ok = 0
        var failed: [String] = []
        let note = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        for chatId in picked {
            if !note.isEmpty {
                if (try? await API.call("/chats/\(chatId)/messages", method: "POST", body: ["text": note]) as Message) != nil { ok += 1 }
                progress += 1
            }
            for it in items {
                do {
                    try await Self.sendOne(it, to: chatId)
                    ok += 1
                } catch {
                    failed.append("\(it.name): \(error.localizedDescription)")
                }
                progress += 1
            }
        }
        sending = false
        if ok > 0 {
            didSend = true
            OxSound.play(.sent)
            Haptic.success()
        }
        let uniq = Array(Set(failed)).sorted()
        if uniq.isEmpty {
            OxAlert.show(icon: "paperplane.fill", title: "Отправлено", message: picked.count == 1 ? "Сообщения отправлены в чат" : "Отправлено в \(picked.count) чата")
            dismiss()
        } else {
            OxAlert.show(icon: "exclamationmark.triangle.fill", tint: .orange, title: ok > 0 ? "Отправлено не всё" : "Не отправилось",
                         message: uniq.prefix(4).joined(separator: "\n"))
            if ok > 0 { dismiss() }
        }
    }

    /// Отправить одно вложение в чат через обычные адреса сообщений
    static func sendOne(_ it: ChatSendItem, to chatId: Int) async throws {
        switch it.kind {
        case .link:
            let _: Message = try await API.call("/chats/\(chatId)/messages", method: "POST", body: ["text": it.url ?? it.name])
        case .text:
            let _: Message = try await API.call("/chats/\(chatId)/messages", method: "POST", body: ["text": String((it.text ?? "").prefix(4000))])
        case .image:
            guard let f = it.file, let img = UIImage(contentsOfFile: f.path), let jpg = API.jpeg(img) else { throw SendError("не удалось прочитать фото") }
            let _: Message = try await API.upload("/chats/\(chatId)/messages", data: jpg)
        case .video:
            guard let f = it.file else { throw SendError("файл не найден") }
            let size = it.size ?? Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if size > 80 * 1024 * 1024 { throw SendError("видео больше 80 МБ") }
            let ext = f.pathExtension.lowercased()
            let mime = ext == "mov" ? "video/quicktime" : ext == "m4v" ? "video/x-m4v" : ext == "webm" ? "video/webm" : "video/mp4"
            let data = try Data(contentsOf: f, options: .mappedIfSafe)
            let secs = (try? await AVURLAsset(url: f).load(.duration))?.seconds ?? 0
            let dur = secs.isFinite ? Int(secs.rounded()) : 0
            let _: Message = try await API.upload("/chats/\(chatId)/messages", fields: ["dur": String(dur)], fileField: "video", data: data,
                                                  filename: "video." + (ext.isEmpty ? "mp4" : ext), mime: mime)
        case .pdf, .document, .audio:
            guard let f = it.file else { throw SendError("файл не найден") }
            let type = UTType(filenameExtension: f.pathExtension) ?? it.uti.flatMap { UTType($0) }
            guard let mime = type?.preferredMIMEType, docMimes.contains(mime) else {
                throw SendError("такой файл нельзя отправить в чат (можно PDF, Word, Excel, PowerPoint, TXT, CSV, ZIP)")
            }
            let size = it.size ?? Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if size > 25 * 1024 * 1024 { throw SendError("файл больше 25 МБ") }
            let data = try Data(contentsOf: f, options: .mappedIfSafe)
            let _: Message = try await API.upload("/chats/\(chatId)/messages", fileField: "doc", data: data, filename: it.name, mime: mime)
        }
    }

    struct SendError: LocalizedError {
        let text: String
        init(_ t: String) { text = t }
        var errorDescription: String? { text }
    }
}
