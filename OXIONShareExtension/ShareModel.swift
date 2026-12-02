import UIKit
import SwiftUI
import UniformTypeIdentifiers
import QuickLookThumbnailing
import LinkPresentation

/// OXIONShareManager: принимает вложения из системного меню «Поделиться», определяет их тип,
/// копирует файлы во временную папку общего контейнера (без загрузки в память) и передаёт в OXION.
@MainActor
@Observable
final class ShareModel {
    enum Phase: Equatable { case loading, ready, saving, done(String), failed(String) }

    struct Entry: Identifiable {
        let id = UUID()
        var item: ShareInbox.Item?
        var title: String
        var subtitle: String = ""
        var symbol: String = "doc"
        var thumb: UIImage?
        var loading = true
        var error: String?
    }

    struct Option: Identifiable, Hashable {
        var id: ShareInbox.Action { action }
        let action: ShareInbox.Action
        let title: String
        let subtitle: String
        let icon: String
        /// продолжение — в приложении OXION
        let needsApp: Bool
    }

    var entries: [Entry] = []
    var comment = ""
    var action: ShareInbox.Action?
    var phase: Phase = .loading
    weak var context: NSExtensionContext?

    private var batchId: String?
    private var dir: URL?
    private var work: Task<Void, Never>?
    private var finished = false

    var ready: [ShareInbox.Item] { entries.compactMap { $0.loading ? nil : $0.item } }
    var isLoading: Bool { entries.contains { $0.loading } }
    var totalBytes: Int64 { ready.reduce(0) { $0 + ($1.size ?? 0) } }

    // MARK: - Что можно сделать с присланным

    var options: [Option] {
        let items = ready
        guard !items.isEmpty else { return [] }
        let kinds = Set(items.map(\.kind))
        let onlyLinks = kinds.isSubset(of: [.link, .text]) && kinds.contains(.link)
        let onlyText = kinds == [.text]
        let media = items.filter { $0.kind == .image || $0.kind == .video }
        var out: [Option] = []
        if onlyLinks {
            out.append(Option(action: .openLink, title: "Открыть в OXION", subtitle: "Во встроенном браузере OXION", icon: "safari", needsApp: true))
        }
        out.append(Option(action: .chat, title: "Отправить в чат",
                          subtitle: "Выберете чаты OXION, когда откроете приложение", icon: "paperplane", needsApp: true))
        let libTitle: String
        let libSub: String
        let libIcon: String
        if kinds == [.image] { libTitle = "В галерею OXION"; libSub = "Фото сохранятся в хранилище на этом iPhone"; libIcon = "photo.on.rectangle" }
        else if kinds == [.video] { libTitle = "Импортировать видео"; libSub = "Видео сохранится в хранилище OXION"; libIcon = "film.stack" }
        else if kinds.isSubset(of: [.image, .video]) { libTitle = "В галерею OXION"; libSub = "Фото и видео — в хранилище OXION"; libIcon = "photo.on.rectangle" }
        else if onlyLinks { libTitle = "Сохранить ссылку"; libSub = "В хранилище OXION, раздел «Ссылки»"; libIcon = "bookmark" }
        else if onlyText { libTitle = "Сохранить заметку"; libSub = "Текст — в хранилище OXION"; libIcon = "note.text" }
        else { libTitle = "В хранилище OXION"; libSub = "Документы и файлы на этом iPhone"; libIcon = "folder" }
        out.append(Option(action: .library, title: libTitle, subtitle: libSub, icon: libIcon, needsApp: false))
        if media.count == 1 && items.count == 1 {
            out.append(Option(action: .story, title: "Сделать историю", subtitle: "Откроется редактор историй OXION", icon: "circle.dashed.inset.filled", needsApp: true))
        }
        return out
    }

    // MARK: - Приём вложений

    func start(_ items: [NSExtensionItem]) {
        ShareInbox.cleanup()
        do {
            let (id, d) = try ShareInbox.makeBatchDir()
            batchId = id
            dir = d
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        var providers: [NSItemProvider] = []
        var sourceText: String?
        for it in items {
            providers += it.attachments ?? []
            if sourceText == nil, let t = it.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { sourceText = t }
        }
        if providers.isEmpty, let t = sourceText {
            // некоторые приложения присылают только текст без вложений
            let p = NSItemProvider(object: t as NSString)
            providers = [p]
        }
        if providers.count > ShareInbox.maxItems {
            providers = Array(providers.prefix(ShareInbox.maxItems))
        }
        entries = providers.map { _ in Entry(title: "Загрузка…") }
        guard let dir else { return }
        work = Task {
            // по два вложения одновременно: быстро и без пиков памяти
            await withTaskGroup(of: Void.self) { group in
                var next = 0
                func add() {
                    guard next < providers.count else { return }
                    let i = next
                    next += 1
                    group.addTask { await self.process(providers[i], index: i, dir: dir) }
                }
                add(); add()
                while await group.next() != nil { add() }
            }
            if Task.isCancelled { return }
            dropDuplicateLinks()
            if ready.isEmpty {
                phase = .failed(entries.compactMap(\.error).first ?? "Не удалось получить содержимое")
            } else {
                phase = .ready
                if action == nil { action = options.first?.action }
                if totalBytes > ShareInbox.maxBatchBytes { phase = .failed("Слишком много данных за раз (больше 4 ГБ)") }
            }
        }
    }

    private func process(_ p: NSItemProvider, index: Int, dir: URL) async {
        do {
            let item = try await Self.read(p, index: index, dir: dir)
            var e = Entry(item: item, title: item.name ?? item.kind.title, symbol: item.kind.symbol, loading: false)
            e.subtitle = [item.kind.title, item.size.map(\.fileSizeText)].compactMap { $0 }.joined(separator: " · ")
            if item.kind == .link, let s = item.url, let u = URL(string: s) {
                e.title = u.host() ?? s
                e.subtitle = s
            }
            if item.kind == .text { e.title = String((item.text ?? "").prefix(60)) }
            entries[index] = e
            // превью — после того как файл уже на месте
            if let f = item.file {
                let url = dir.appendingPathComponent(f)
                if let img = await Self.thumbnail(url) { entries[index].thumb = img }
            } else if item.kind == .link, let s = item.url, let u = URL(string: s) {
                if let meta = await Self.linkMeta(u) {
                    if let t = meta.0, !t.isEmpty { entries[index].title = t; entries[index].item?.name = t }
                    if let img = meta.1 { entries[index].thumb = img }
                }
            }
        } catch {
            entries[index] = Entry(title: "Не получилось", subtitle: error.localizedDescription, symbol: "exclamationmark.triangle",
                                   loading: false, error: error.localizedDescription)
        }
    }

    /// Safari иногда присылает ссылку дважды (как URL и как текст) — оставляем одну
    private func dropDuplicateLinks() {
        var seen = Set<String>()
        entries = entries.filter { e in
            guard let it = e.item, it.kind == .link, let u = it.url else { return true }
            return seen.insert(u).inserted
        }
    }

    // MARK: - Чтение одного вложения (без главного потока)

    nonisolated static func read(_ p: NSItemProvider, index: Int, dir: URL) async throws -> ShareInbox.Item {
        let types = p.registeredTypeIdentifiers.compactMap { UTType($0) }
        let isFileURL = types.contains { $0.conforms(to: .fileURL) }

        // 1) ссылка на сайт
        if !isFileURL, let t = types.first(where: { $0.conforms(to: .url) }),
           let u = try? await loadURL(p, t.identifier), let s = u.scheme?.lowercased(), s == "http" || s == "https" {
            return ShareInbox.Item(kind: .link, name: nil, uti: t.identifier, url: u.absoluteString)
        }
        // 2) файл: видео → фото → PDF → аудио → любой документ
        var fileType = types.first { $0.conforms(to: .movie) || $0.conforms(to: .video) }
            ?? types.first { $0.conforms(to: .image) }
            ?? types.first { $0.conforms(to: .pdf) }
            ?? types.first { $0.conforms(to: .audio) }
            ?? types.first { ($0.conforms(to: .data) || $0.conforms(to: .package)) && !$0.conforms(to: .text) && !$0.conforms(to: .url) }
        if fileType == nil, isFileURL {
            // файл из «Файлов» с текстовым содержимым (txt, csv, json…) — тоже документ
            fileType = types.first { $0.conforms(to: .text) && !$0.conforms(to: .url) } ?? .data
        }
        if let t = fileType {
            do {
                let (url, name, size) = try await copyRepresentation(p, type: t, dir: dir, index: index)
                let real = UTType(filenameExtension: url.pathExtension) ?? t
                return ShareInbox.Item(kind: ShareInbox.kind(for: real), file: url.lastPathComponent, name: name, uti: real.identifier, size: size)
            } catch let e as ShareInbox.ShareError {
                throw e
            } catch {
                // запасной путь: приложение отдаёт картинку объектом, а не файлом
                if t.conforms(to: .image), let item = try? await imageObject(p, dir: dir, index: index) { return item }
                if !types.contains(where: { $0.conforms(to: .text) }) { throw error }
            }
        }
        // 3) текст (если это одна ссылка — превращаем в ссылку)
        if let t = types.first(where: { $0.conforms(to: .plainText) }) ?? types.first(where: { $0.conforms(to: .text) }) {
            let obj = try await loadItem(p, t.identifier)
            var text: String?
            if let s = obj as? String { text = s }
            else if let a = obj as? NSAttributedString { text = a.string }
            else if let d = obj as? Data { text = String(data: d, encoding: .utf8) }
            else if let u = obj as? URL, u.isFileURL, let s = try? String(contentsOf: u, encoding: .utf8) { text = s }
            let s = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { throw ShareInbox.ShareError.unsupported("пустой текст") }
            if !s.contains(where: \.isWhitespace), let u = URL(string: s), let sc = u.scheme?.lowercased(), sc == "http" || sc == "https" {
                return ShareInbox.Item(kind: .link, uti: UTType.url.identifier, url: u.absoluteString)
            }
            return ShareInbox.Item(kind: .text, name: "Текст", uti: t.identifier, text: String(s.prefix(100_000)))
        }
        throw ShareInbox.ShareError.unsupported(p.suggestedName ?? types.first?.localizedDescription ?? "неизвестный")
    }

    /// Копировать файл из провайдера, пока он доступен (внутри обработчика), — потоково, без чтения в память
    nonisolated static func copyRepresentation(_ p: NSItemProvider, type: UTType, dir: URL, index: Int) async throws -> (URL, String, Int64) {
        let suggested = p.suggestedName
        return try await withCheckedThrowingContinuation { c in
            _ = p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, err in
                guard let url else { c.resume(throwing: err ?? CocoaError(.fileReadUnknown)); return }
                do {
                    let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    let ext = url.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "") : url.pathExtension
                    var base = suggested ?? url.deletingPathExtension().lastPathComponent
                    if !(base as NSString).pathExtension.isEmpty, (base as NSString).pathExtension.lowercased() != ext.lowercased() {
                        base = (base as NSString).deletingPathExtension
                    }
                    let name = ShareInbox.sanitize(base, fallbackExt: ext)
                    if size > ShareInbox.maxFileBytes { throw ShareInbox.ShareError.tooLarge(name) }
                    let dest = dir.appendingPathComponent("\(index)_\(name)")
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.copyItem(at: url, to: dest)
                    c.resume(returning: (dest, name, size))
                } catch {
                    c.resume(throwing: error)
                }
            }
        }
    }

    nonisolated static func imageObject(_ p: NSItemProvider, dir: URL, index: Int) async throws -> ShareInbox.Item {
        let obj = try await loadItem(p, UTType.image.identifier)
        var data: Data?
        if let img = obj as? UIImage { data = img.jpegData(compressionQuality: 0.92) }
        else if let d = obj as? Data { data = d }
        else if let u = obj as? URL, u.isFileURL {
            let dest = dir.appendingPathComponent("\(index)_\(ShareInbox.sanitize(u.lastPathComponent, fallbackExt: "jpg"))")
            try FileManager.default.copyItem(at: u, to: dest)
            let size = Int64((try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return ShareInbox.Item(kind: .image, file: dest.lastPathComponent, name: u.lastPathComponent, uti: UTType.image.identifier, size: size)
        }
        guard let data else { throw ShareInbox.ShareError.unsupported("изображение") }
        let name = ShareInbox.sanitize(p.suggestedName ?? "Фото", fallbackExt: "jpg")
        let dest = dir.appendingPathComponent("\(index)_\(name)")
        try data.write(to: dest, options: ShareInbox.protectedWrite)
        return ShareInbox.Item(kind: .image, file: dest.lastPathComponent, name: name, uti: UTType.jpeg.identifier, size: Int64(data.count))
    }

    nonisolated static func loadItem(_ p: NSItemProvider, _ type: String) async throws -> NSSecureCoding? {
        try await withCheckedThrowingContinuation { c in
            p.loadItem(forTypeIdentifier: type, options: nil) { obj, err in
                if let err { c.resume(throwing: err) } else { c.resume(returning: obj) }
            }
        }
    }

    nonisolated static func loadURL(_ p: NSItemProvider, _ type: String) async throws -> URL? {
        let obj = try await loadItem(p, type)
        if let u = obj as? URL { return u }
        if let s = obj as? String { return URL(string: s) }
        if let d = obj as? Data { return URL(dataRepresentation: d, relativeTo: nil) }
        return nil
    }

    /// Превью любого файла (фото, видео, PDF, документы) — системой, с маленьким размером
    nonisolated static func thumbnail(_ url: URL) async -> UIImage? {
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 240, height: 240), scale: 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req).uiImage
    }

    /// Заголовок и картинка страницы (как превью ссылки в Telegram), не дольше 6 секунд
    static func linkMeta(_ url: URL) async -> (String?, UIImage?)? {
        let provider = LPMetadataProvider()
        provider.timeout = 6
        guard let meta = try? await provider.startFetchingMetadata(for: url) else { return nil }
        var img: UIImage?
        if let ip = meta.imageProvider ?? meta.iconProvider {
            img = await withCheckedContinuation { (c: CheckedContinuation<UIImage?, Never>) in
                ip.loadObject(ofClass: UIImage.self) { o, _ in c.resume(returning: o as? UIImage) }
            }
            if let i = img, max(i.size.width, i.size.height) > 600 {
                img = i.preparingThumbnail(of: CGSize(width: 480, height: 480 * i.size.height / max(i.size.width, 1)))
            }
        }
        return (meta.title, img)
    }

    // MARK: - Готово / Отмена

    func finish() {
        guard let action, let batchId, phase == .ready else { return }
        phase = .saving
        let items = ready
        let note = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                if action == .library {
                    // в хранилище пишем сразу — приложение открывать не нужно
                    for (i, it) in items.enumerated() {
                        let c = i == 0 && !note.isEmpty ? note : nil
                        if it.kind.isFile, let f = it.file, let d = dir {
                            try OxLibrary.add(kind: it.kind, moving: d.appendingPathComponent(f), name: it.name ?? f, uti: it.uti, comment: c)
                        } else if it.kind == .link {
                            try OxLibrary.add(kind: .link, moving: nil, name: it.name ?? URL(string: it.url ?? "")?.host() ?? "Ссылка", url: it.url, comment: c)
                        } else if it.kind == .text {
                            try OxLibrary.add(kind: .text, moving: nil, name: String((it.text ?? "Заметка").prefix(40)), text: it.text, comment: c)
                        }
                    }
                    ShareInbox.remove(batchId)
                    done(items.count == 1 ? "Сохранено в хранилище OXION" : "Сохранено в хранилище OXION: \(items.count)")
                } else {
                    let b = ShareInbox.Batch(id: batchId, created: Date(), action: action, comment: note.isEmpty ? nil : note, items: items)
                    try ShareInbox.commit(b)
                    switch action {
                    case .chat: done("Готово! Откройте OXION — выберите чаты, и всё отправится")
                    case .story: done("Готово! Откройте OXION — история откроется в редакторе")
                    case .openLink: done("Готово! Ссылка откроется, когда вы зайдёте в OXION")
                    case .library: break
                    }
                }
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func done(_ text: String) {
        finished = true
        withAnimation(.spring(duration: 0.45, bounce: 0.35)) { phase = .done(text) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            try? await Task.sleep(for: .milliseconds(1300))
            context?.completeRequest(returningItems: [], completionHandler: nil)
        }
    }

    func cancel() {
        work?.cancel()
        if !finished, let batchId { ShareInbox.remove(batchId) }
        context?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    }
}
