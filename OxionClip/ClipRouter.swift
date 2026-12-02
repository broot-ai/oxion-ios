import SwiftUI

/// Маршрутизация App Clip: какой экран показать по ссылке запуска.
/// …/q/<код> — единые QR-коды OXION (назначение хранится на сервере и может меняться без перепечатки);
/// …/clip/exercise/12, /clip/trainer/34, /clip/tag/<id>, /clip/workout/start, /clip/food — прямые ссылки.
@MainActor
@Observable
final class ClipRouter {
    enum Screen: Equatable {
        case home
        case loading
        case exercise(ClipExercise)
        case workout(ClipWorkout)
        case food(ClipFood)
        case product(ClipProduct)
        case club(ClipClub)
        case trainer(ClipTrainer)
        case user(ClipUser)
        case promo(title: String?, note: String?)
        case error(String)
    }

    var screen: Screen = .home
    /// код QR, по которому запустились (для статистики и передачи в полное приложение)
    private(set) var code: String?
    private(set) var launchURL: URL?

    func open(_ url: URL) {
        launchURL = url
        ClipHandoff.save(url)
        let p = url.pathComponents.filter { $0 != "/" }
        if p.count >= 2, p[0] == "q", Self.isCode(p[1]) {
            code = p[1]
            screen = .loading
            Task { await resolveQR(p[1]) }
            return
        }
        if let i = p.firstIndex(of: "clip"), p.count > i + 1 {
            let kind = p[i + 1], v = p.count > i + 2 ? p[i + 2] : ""
            screen = .loading
            Task { await loadDirect(kind, v) }
            return
        }
        screen = .home
    }

    static func isCode(_ s: String) -> Bool {
        (6...16).contains(s.count) && s.allSatisfy { "0123456789abcdefghjkmnpqrstvwxyz".contains($0) }
    }

    /// Счётчик для аналитики OXION: только событие, без персональных данных
    func track(_ ev: String) {
        guard let code, let u = URL(string: "\(clipServer)/api/qr/\(code)/event") else { return }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["ev": ev])
        URLSession.shared.dataTask(with: r).resume()
    }

    func showDemo(_ key: String = "start") {
        screen = .loading
        Task { await loadDirect("workout", key) }
    }

    func showFood() {
        screen = .loading
        Task { await loadDirect("food", "") }
    }

    // MARK: загрузка

    private struct Envelope<T: Decodable>: Decodable {
        struct Clip: Decodable { let screen: String }
        let kind: String
        let title: String?
        let note: String?
        let clip: Clip
        let data: T
    }
    private struct Empty: Decodable {}

    private func resolveQR(_ code: String) async {
        guard let url = URL(string: "\(clipServer)/api/qr/\(code)?client=clip") else { return }
        do {
            let data = try await Self.fetch(url)
            let head = try Self.decoder.decode(Envelope<Empty>.self, from: data)
            switch head.clip.screen {
            case "exercise": screen = .exercise(try Self.decoder.decode(Envelope<ClipExercise>.self, from: data).data)
            case "workout": screen = .workout(try Self.decoder.decode(Envelope<ClipWorkout>.self, from: data).data)
            case "food": screen = .food(try Self.decoder.decode(Envelope<ClipFood>.self, from: data).data)
            case "product": screen = .product(try Self.decoder.decode(Envelope<ClipProduct>.self, from: data).data)
            case "club": screen = .club(try Self.decoder.decode(Envelope<ClipClub>.self, from: data).data)
            case "trainer":
                let t = try Self.decoder.decode(Envelope<ClipTrainer>.self, from: data).data
                await loadDirect("trainer", String(t.id))
            default:
                if head.kind == "user", let u = try? Self.decoder.decode(Envelope<ClipUser>.self, from: data).data { screen = .user(u) }
                else if head.kind == "promo" { screen = .promo(title: head.title, note: head.note) }
                else { screen = .home }
            }
        } catch let e as ClipError {
            screen = .error(e.text)
        } catch {
            screen = .error("Не удалось открыть QR-код. Проверьте интернет.")
        }
    }

    private func loadDirect(_ kind: String, _ v: String) async {
        let safe = v.filter { $0.isLetter || $0.isNumber }
        let path: String
        switch kind {
        case "exercise": path = "/api/public/exercise/\(safe)"
        case "trainer": path = "/api/public/trainer/\(safe)"
        case "tag": path = "/api/public/tag/\(safe)"
        case "workout": path = "/api/public/demo/\(safe.isEmpty ? "start" : safe)"
        case "food": path = "/api/public/food"
        default: screen = .home; return
        }
        guard let url = URL(string: clipServer + path) else { return }
        do {
            let data = try await Self.fetch(url)
            switch kind {
            case "exercise": screen = .exercise(try Self.decoder.decode(ClipExercise.self, from: data))
            case "trainer": screen = .trainer(try Self.decoder.decode(ClipTrainer.self, from: data))
            case "tag":
                let t = try Self.decoder.decode(ClipTag.self, from: data)
                screen = .club(ClipClub(name: t.name ?? "Клуб OXION", kindName: "Метка в зале", city: t.city, address: nil,
                                        about: "Поднесите iPhone к метке в полном OXION — посещение засчитается в статистику."))
            case "workout": screen = .workout(try Self.decoder.decode(ClipWorkout.self, from: data))
            case "food": screen = .food(try Self.decoder.decode(ClipFood.self, from: data))
            default: screen = .home
            }
        } catch let e as ClipError {
            screen = .error(e.text)
        } catch {
            screen = .error("Нет соединения. Проверьте интернет.")
        }
    }

    struct ClipError: Error { let text: String }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    static func fetch(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url, timeoutInterval: 12)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { throw ClipError(text: "Не нашли: QR-код выключен, а страница скрыта или удалена.") }
        if code == 429 { throw ClipError(text: "Слишком много запросов. Попробуйте через минуту.") }
        guard (200..<300).contains(code) else { throw ClipError(text: "Сервер OXION недоступен. Попробуйте позже.") }
        return data
    }
}

/// Передача контекста в полную версию: после установки OXION откроет то, что пользователь смотрел в App Clip.
/// Файл в общем контейнере App Group (App Clip и приложение — одна группа), без персональных данных — только ссылка.
enum ClipHandoff {
    static func save(_ url: URL) {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.ru.oxion.app") else { return }
        let obj: [String: Any] = ["link": url.absoluteString, "at": Date().timeIntervalSince1970]
        if let d = try? JSONSerialization.data(withJSONObject: obj) {
            try? d.write(to: dir.appendingPathComponent("clip_handoff.json"), options: .atomic)
        }
    }
}

// MARK: - Данные

struct ClipExercise: Decodable, Equatable {
    let id: Int?
    let name: String
    let muscleName: String?
    let technique: String?
    let image: String?
}

struct ClipWorkout: Decodable, Equatable {
    struct Item: Decodable, Equatable, Identifiable {
        let id: Int
        let name: String
        let muscleName: String?
        let sets: Int
        let reps: String
        let technique: String?
        let image: String?
        enum CodingKeys: String, CodingKey { case id, name, muscleName, sets, reps, technique, image }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(Int.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            muscleName = try c.decodeIfPresent(String.self, forKey: .muscleName)
            sets = (try? c.decode(Int.self, forKey: .sets)) ?? 3
            reps = (try? c.decode(String.self, forKey: .reps)) ?? (try? c.decode(Int.self, forKey: .reps)).map(String.init) ?? "10"
            technique = try c.decodeIfPresent(String.self, forKey: .technique)
            image = try c.decodeIfPresent(String.self, forKey: .image)
        }
    }
    let key: String?
    let title: String
    let about: String?
    let items: [Item]
}

struct ClipFood: Decodable, Equatable {
    struct Plan: Decodable, Equatable, Identifiable {
        var id: String { code ?? title }
        let code: String?
        let title: String
        let price: Int?
        let days: Int?
        let meals: Int?
        let features: [String]?
    }
    let plans: [Plan]
}

struct ClipProduct: Decodable, Equatable {
    let id: Int?
    let title: String
    let description: String?
    let price: Int?
    let store: String?
    let city: String?
    let photo: String?
}

struct ClipClub: Decodable, Equatable {
    let name: String
    let kindName: String?
    let city: String?
    let address: String?
    let about: String?
}

struct ClipUser: Decodable, Equatable {
    let name: String?
    let username: String?
    let city: String?
    let bio: String?
    let photo: String?
}

struct ClipTrainer: Decodable, Equatable {
    let id: Int
    let name: String?
    let city: String?
    let bio: String?
    let directions: [String]?
    let price: Double?
    let experience: Double?
    let rating: Double?
    let photo: String?
}

struct ClipTag: Decodable {
    let name: String?
    let city: String?
}

func clipMediaURL(_ s: String?) -> URL? {
    guard let s, !s.isEmpty else { return nil }
    return URL(string: s.hasPrefix("http") ? s : clipServer + s)
}
