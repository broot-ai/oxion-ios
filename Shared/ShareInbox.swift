import Foundation
import UniformTypeIdentifiers

/// Обмен между расширением «Поделиться» (OXIONShareExtension) и приложением OXION.
///
/// Как устроено:
///  - расширение копирует присланные файлы в папку партии внутри общего контейнера App Group
///    (`group.ru.oxion.app/ShareInbox/<id>/`) и последним шагом атомарно пишет `manifest.json`;
///  - приложение при открытии забирает только партии с манифестом (недописанные пропускает),
///    переносит файлы к себе и удаляет партию.
/// Никаких UserDefaults: только файлы в общем контейнере, с защитой данных iOS (файлы зашифрованы, пока телефон заблокирован).
enum ShareInbox {
    static let group = "group.ru.oxion.app"
    static let manifestName = "manifest.json"
    /// пределы, чтобы расширение не упиралось в лимиты памяти и места
    static let maxItems = 20
    static let maxFileBytes: Int64 = 2 * 1024 * 1024 * 1024      // 2 ГБ на файл
    static let maxBatchBytes: Int64 = 4 * 1024 * 1024 * 1024     // 4 ГБ на одну отправку

    enum Kind: String, Codable {
        case link, text, image, video, pdf, document, audio

        var title: String {
            switch self {
            case .link: return "Ссылка"
            case .text: return "Текст"
            case .image: return "Фото"
            case .video: return "Видео"
            case .pdf: return "PDF"
            case .document: return "Документ"
            case .audio: return "Аудио"
            }
        }
        var symbol: String {
            switch self {
            case .link: return "link"
            case .text: return "text.alignleft"
            case .image: return "photo"
            case .video: return "video"
            case .pdf: return "doc.richtext"
            case .document: return "doc"
            case .audio: return "waveform"
            }
        }
        var isFile: Bool { ![.link, .text].contains(self) }
    }

    /// Что сделать с присланным, когда пользователь откроет OXION
    enum Action: String, Codable {
        /// сохранить в хранилище OXION (галерея, видео, документы, ссылки, заметки)
        case library
        /// открыть ссылку во встроенном браузере OXION
        case openLink
        /// отправить в чаты OXION
        case chat
        /// сделать историю из фото или видео
        case story
    }

    struct Item: Codable, Identifiable, Hashable {
        var id: String = UUID().uuidString
        var kind: Kind
        /// имя файла внутри папки партии
        var file: String?
        /// исходное имя для показа
        var name: String?
        var uti: String?
        var size: Int64?
        var url: String?
        var text: String?
    }

    struct Batch: Codable, Identifiable, Hashable {
        var id: String
        var created: Date
        var action: Action
        var comment: String?
        var items: [Item]
        var version = 1
    }

    // MARK: - Папки

    /// для автотестов: подменить общий контейнер обычной папкой
    nonisolated(unsafe) static var containerOverride: URL?
    static var container: URL? { containerOverride ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }

    static var root: URL? { container?.appendingPathComponent("ShareInbox", isDirectory: true) }

    /// Защита данных iOS: файл зашифрован, пока iPhone заблокирован (кроме уже открытых)
    static var protectedDir: [FileAttributeKey: Any] {
        #if os(iOS)
        return [.protectionKey: FileProtectionType.completeUnlessOpen]
        #else
        return [:]
        #endif
    }
    static var protectedWrite: Data.WritingOptions {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUnlessOpen]
        #else
        return [.atomic]
        #endif
    }

    static func dir(_ batchId: String) -> URL? {
        guard isSafeId(batchId) else { return nil }
        return root?.appendingPathComponent(batchId, isDirectory: true)
    }

    static func fileURL(_ batch: Batch, _ item: Item) -> URL? {
        guard let f = item.file, isSafeName(f) else { return nil }
        return dir(batch.id)?.appendingPathComponent(f)
    }

    /// Создать пустую папку для новой партии
    static func makeBatchDir() throws -> (String, URL) {
        guard let root else { throw ShareError.noContainer }
        let id = UUID().uuidString
        let d = root.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: protectedDir)
        return (id, d)
    }

    /// Последний шаг расширения: манифест пишется атомарно — до этого момента приложение партию не видит
    static func commit(_ batch: Batch) throws {
        guard let d = dir(batch.id) else { throw ShareError.noContainer }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .millisecondsSince1970
        let data = try enc.encode(batch)
        try data.write(to: d.appendingPathComponent(manifestName), options: protectedWrite)
    }

    /// Готовые партии (с манифестом), старые первыми
    static func pending() -> [Batch] {
        guard let root, let dirs = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .millisecondsSince1970
        var out: [Batch] = []
        for d in dirs where isSafeId(d.lastPathComponent) {
            guard let data = try? Data(contentsOf: d.appendingPathComponent(manifestName)),
                  var b = try? dec.decode(Batch.self, from: data), b.id == d.lastPathComponent else { continue }
            // файлы, которых нет на месте или с подозрительными именами, отбрасываем
            b.items = b.items.filter { it in
                guard it.kind.isFile else { return true }
                guard let u = fileURL(b, it) else { return false }
                return FileManager.default.fileExists(atPath: u.path)
            }
            out.append(b)
        }
        return out.sorted { $0.created < $1.created }
    }

    static func remove(_ batchId: String) {
        guard let d = dir(batchId) else { return }
        try? FileManager.default.removeItem(at: d)
    }

    /// Уборка: недописанные партии старше часа (расширение закрыли посреди копирования) и забытые старше 14 дней
    static func cleanup() {
        guard let root, let dirs = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey]) else { return }
        let now = Date()
        for d in dirs {
            let created = (try? d.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? now
            let hasManifest = FileManager.default.fileExists(atPath: d.appendingPathComponent(manifestName).path)
            if (!hasManifest && now.timeIntervalSince(created) > 3600) || now.timeIntervalSince(created) > 14 * 86400 {
                try? FileManager.default.removeItem(at: d)
            }
        }
    }

    // MARK: - Типы

    /// Определить вид содержимого по UTType
    static func kind(for type: UTType) -> Kind {
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return .document
    }

    /// Безопасное имя файла: без путей и служебных символов
    static func sanitize(_ name: String, fallbackExt: String?) -> String {
        var n = (name as NSString).lastPathComponent
        n = String(n.unicodeScalars.map { CharacterSet(charactersIn: "/\\:*?\"<>|\u{0}").contains($0) || $0.properties.generalCategory == .control ? "_" : Character($0) })
        n = n.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if n.isEmpty { n = "file" }
        if n.count > 120 { n = String(n.suffix(120)) }
        if (n as NSString).pathExtension.isEmpty, let e = fallbackExt, !e.isEmpty { n += "." + e }
        return n
    }

    static func isSafeId(_ s: String) -> Bool { UUID(uuidString: s) != nil }
    static func isSafeName(_ s: String) -> Bool {
        !s.isEmpty && !s.contains("/") && !s.contains("\\") && s != "." && s != ".." && !s.hasPrefix(".") && s != manifestName
    }

    enum ShareError: LocalizedError {
        case noContainer, tooLarge(String), tooMany, unsupported(String)
        var errorDescription: String? {
            switch self {
            case .noContainer: return "Нет доступа к общей папке OXION. Откройте приложение OXION хотя бы один раз."
            case .tooLarge(let n): return "«\(n)» больше 2 ГБ"
            case .tooMany: return "Можно отправить до \(ShareInbox.maxItems) файлов за раз"
            case .unsupported(let n): return "Формат «\(n)» не поддерживается"
            }
        }
    }
}
