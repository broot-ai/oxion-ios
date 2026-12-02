// Автотесты обмена «Поделиться» ↔ OXION (Shared/ShareInbox.swift, Shared/OxLibrary.swift).
// Запуск на Mac: swiftc Shared/ShareInbox.swift Shared/OxLibrary.swift scripts/share_tests/main.swift -o /tmp/st && /tmp/st
import Foundation
import UniformTypeIdentifiers

var pass = 0, failN = 0
func check(_ name: String, _ ok: Bool, _ info: String = "") {
    if ok { pass += 1 } else { failN += 1 }
    print((ok ? "PASS  " : "FAIL  ") + name + (info.isEmpty ? "" : "  — " + info))
}
let fm = FileManager.default
let base = fm.temporaryDirectory.appendingPathComponent("oxion-share-tests-\(UUID().uuidString)")
try fm.createDirectory(at: base, withIntermediateDirectories: true)
ShareInbox.containerOverride = base
defer { try? fm.removeItem(at: base) }

// 1. имена файлов
check("имя: путь обрезается до файла", ShareInbox.sanitize("../../etc/passwd", fallbackExt: nil) == "passwd")
check("имя: запрещённые символы заменяются", !ShareInbox.sanitize("a:b*c?.pdf", fallbackExt: nil).contains(where: { ":*?".contains($0) }))
check("имя: пустое → file.ext", ShareInbox.sanitize("   ", fallbackExt: "jpg") == "file.jpg")
check("имя: без расширения → добавляется", ShareInbox.sanitize("IMG_0001", fallbackExt: "heic") == "IMG_0001.heic")
check("имя: длинное режется до 120", ShareInbox.sanitize(String(repeating: "a", count: 300) + ".pdf", fallbackExt: nil).count <= 120)
check("имя: скрытые файлы и manifest запрещены", !ShareInbox.isSafeName(".hidden") && !ShareInbox.isSafeName("manifest.json") && !ShareInbox.isSafeName("a/b") && ShareInbox.isSafeName("0_photo.jpg"))
check("id партии только UUID", ShareInbox.isSafeId(UUID().uuidString) && !ShareInbox.isSafeId("../x") && ShareInbox.dir("..") == nil)

// 2. типы
check("тип: PDF", ShareInbox.kind(for: .pdf) == .pdf)
check("тип: JPEG и HEIC → фото", ShareInbox.kind(for: .jpeg) == .image && ShareInbox.kind(for: .heic) == .image)
check("тип: MOV и MP4 → видео", ShareInbox.kind(for: .quickTimeMovie) == .video && ShareInbox.kind(for: .mpeg4Movie) == .video)
check("тип: MP3 → аудио", ShareInbox.kind(for: .mp3) == .audio)
check("тип: DOCX и ZIP → документ", ShareInbox.kind(for: UTType(filenameExtension: "docx")!) == .document && ShareInbox.kind(for: .zip) == .document)

// 3. партия: пока нет манифеста, приложение её не видит
let (id, dir) = try ShareInbox.makeBatchDir()
try Data("hello".utf8).write(to: dir.appendingPathComponent("0_note.pdf"))
check("недописанная партия невидима", ShareInbox.pending().isEmpty)
var b = ShareInbox.Batch(id: id, created: Date(), action: .chat, comment: "Смотри", items: [
    .init(kind: .pdf, file: "0_note.pdf", name: "note.pdf", uti: UTType.pdf.identifier, size: 5),
    .init(kind: .link, url: "https://oxion.app"),
    .init(kind: .image, file: "../../secret.jpg", name: "x"),       // попытка выйти из папки
    .init(kind: .video, file: "1_missing.mov", name: "y"),           // файла нет
])
try ShareInbox.commit(b)
let got = ShareInbox.pending()
check("готовая партия видна", got.count == 1 && got[0].id == id && got[0].action == .chat && got[0].comment == "Смотри")
check("подозрительные и отсутствующие файлы отброшены", got.first?.items.map(\.kind) == [.pdf, .link], "\(got.first?.items.map(\.kind) ?? [])")
check("путь файла внутри своей папки", ShareInbox.fileURL(got[0], got[0].items[0])?.deletingLastPathComponent().lastPathComponent == id)

// 4. подмена id в манифесте не проходит
let (id2, dir2) = try ShareInbox.makeBatchDir()
b.id = UUID().uuidString
let enc = JSONEncoder(); enc.dateEncodingStrategy = .millisecondsSince1970
try enc.encode(b).write(to: dir2.appendingPathComponent(ShareInbox.manifestName))
check("манифест с чужим id игнорируется", !ShareInbox.pending().contains { $0.id == id2 || $0.id == b.id })

// 5. уборка: старая недописанная партия удаляется, свежая — нет
let (_, oldDir) = try ShareInbox.makeBatchDir()
try fm.setAttributes([.creationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: oldDir.path)
let (_, freshDir) = try ShareInbox.makeBatchDir()
ShareInbox.cleanup()
check("уборка: зависшая партия старше часа удалена", !fm.fileExists(atPath: oldDir.path))
check("уборка: свежая партия на месте", fm.fileExists(atPath: freshDir.path))
check("уборка: готовая партия на месте", fm.fileExists(atPath: dir.path))
ShareInbox.remove(id)
check("партия удаляется целиком", !fm.fileExists(atPath: dir.path))

// 6. хранилище
let src = base.appendingPathComponent("src.jpg")
try Data(repeating: 7, count: 2048).write(to: src)
let e1 = try OxLibrary.add(kind: .image, moving: src, name: "Тренировка.jpg", uti: UTType.jpeg.identifier, comment: "до/после")
check("хранилище: файл перенесён, а не скопирован", !fm.fileExists(atPath: src.path) && fm.fileExists(atPath: OxLibrary.fileURL(e1)!.path))
check("хранилище: размер записан", e1.size == 2048)
Thread.sleep(forTimeInterval: 0.01)
let e2 = try OxLibrary.add(kind: .link, moving: nil, name: "OXION", url: "https://oxion.app")
let list = OxLibrary.list()
check("хранилище: список, новые сверху", list.map(\.id) == [e2.id, e1.id])
OxLibrary.rename(e1, to: "  Прогресс  ")
check("хранилище: переименование", OxLibrary.list().first { $0.id == e1.id }?.name == "Прогресс")
OxLibrary.delete(e1)
check("хранилище: удаление", OxLibrary.list().map(\.id) == [e2.id] && OxLibrary.fileURL(e1).map { !fm.fileExists(atPath: $0.path) } == true)
check("хранилище: объём считается", OxLibrary.totalBytes() == 0)

print("\nИтого: \(pass) прошло, \(failN) не прошло")
exit(failN == 0 ? 0 : 1)
