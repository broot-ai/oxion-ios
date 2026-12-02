import Foundation
import UniformTypeIdentifiers

/// Хранилище OXION на устройстве: галерея фото, видео, документы, ссылки и заметки.
/// Лежит в общем контейнере App Group, поэтому в него сразу пишет и расширение «Поделиться», и само приложение.
/// Каждый элемент — своя папка `Library/<id>/` с файлом и `meta.json` (без общего индекса — нет гонок при записи из двух процессов).
/// Данные не уходят на сервер, пока пользователь сам их куда-то не отправит.
enum OxLibrary {
    struct Entry: Codable, Identifiable, Hashable {
        var id: String
        var kind: ShareInbox.Kind
        var name: String
        var file: String?
        var uti: String?
        var size: Int64?
        var created: Date
        var url: String?
        var text: String?
        var comment: String?
    }

    static var root: URL? { ShareInbox.container?.appendingPathComponent("Library", isDirectory: true) }

    static func fileURL(_ e: Entry) -> URL? {
        guard let f = e.file, ShareInbox.isSafeName(f), ShareInbox.isSafeId(e.id) else { return nil }
        return root?.appendingPathComponent(e.id, isDirectory: true).appendingPathComponent(f)
    }

    /// Добавить элемент. Если передан файл — он ПЕРЕМЕЩАЕТСЯ в хранилище (без копирования больших файлов в память).
    @discardableResult
    static func add(kind: ShareInbox.Kind, moving source: URL?, name: String, uti: String? = nil,
                    url: String? = nil, text: String? = nil, comment: String? = nil) throws -> Entry {
        guard let root else { throw ShareInbox.ShareError.noContainer }
        let id = UUID().uuidString
        let d = root.appendingPathComponent(id, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: d, withIntermediateDirectories: true, attributes: ShareInbox.protectedDir)
        var e = Entry(id: id, kind: kind, name: name, uti: uti, created: Date(), url: url, text: text, comment: comment)
        if let source {
            let fname = ShareInbox.sanitize(name, fallbackExt: source.pathExtension)
            let dest = d.appendingPathComponent(fname)
            do { try fm.moveItem(at: source, to: dest) } catch { try fm.copyItem(at: source, to: dest) }
            e.file = fname
            e.size = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value
        }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        try enc.encode(e).write(to: d.appendingPathComponent("meta.json"), options: ShareInbox.protectedWrite)
        return e
    }

    static func list() -> [Entry] {
        guard let root, let dirs = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        return dirs.compactMap { d -> Entry? in
            guard ShareInbox.isSafeId(d.lastPathComponent),
                  let data = try? Data(contentsOf: d.appendingPathComponent("meta.json")),
                  let e = try? dec.decode(Entry.self, from: data), e.id == d.lastPathComponent else { return nil }
            return e
        }
        .sorted { $0.created > $1.created }
    }

    static func delete(_ e: Entry) {
        guard ShareInbox.isSafeId(e.id), let d = root?.appendingPathComponent(e.id, isDirectory: true) else { return }
        try? FileManager.default.removeItem(at: d)
    }

    static func rename(_ e: Entry, to name: String) {
        guard ShareInbox.isSafeId(e.id), let d = root?.appendingPathComponent(e.id, isDirectory: true) else { return }
        var n = e
        n.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !n.name.isEmpty else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        try? enc.encode(n).write(to: d.appendingPathComponent("meta.json"), options: ShareInbox.protectedWrite)
    }

    /// Сколько места занимает хранилище
    static func totalBytes() -> Int64 { list().reduce(0) { $0 + ($1.size ?? 0) } }
}
