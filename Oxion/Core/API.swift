import Foundation
import UIKit
import Observation

struct APIError: LocalizedError {
    let message: String
    let status: Int
    var errorDescription: String? { message }
}

private struct ErrorBody: Decodable { let error: String? }

/// Пустой ответ вида {"ok": true}
struct OK: Decodable { let ok: Bool? }

extension Notification.Name {
    static let oxionUnauthorized = Notification.Name("oxionUnauthorized")
}

/// Клиент API сервера Oxion (тот же worker.js, что и у PWA).
enum API {
    static var token: String? {
        get { Keychain.get("token") }
        set { Keychain.set("token", newValue) }
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    static func url(_ path: String, query: [String: String] = [:]) -> URL {
        let full = AppSettings.serverURL.appendingPathComponent("api" + path)
        var c = URLComponents(url: full, resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return c.url ?? full
    }

    private static func request(_ path: String, method: String, query: [String: String] = [:]) -> URLRequest {
        var req = URLRequest(url: url(path, query: query))
        req.httpMethod = method
        // 15 с: если адрес «висит», быстрее переходим на запасной
        req.timeoutInterval = 15
        if let t = token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        req.setValue(L10n.lang, forHTTPHeaderField: "X-Lang")
        return req
    }

    static func call<T: Decodable>(_ path: String,
                                   method: String = "GET",
                                   query: [String: String] = [:],
                                   body: [String: Any]? = nil) async throws -> T {
        var req = request(path, method: method, query: query)
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await send(req)
    }

    /// Отправка файла (фото) формой multipart/form-data
    static func upload<T: Decodable>(_ path: String,
                                     fields: [String: String] = [:],
                                     fileField: String = "file",
                                     data: Data,
                                     filename: String = "photo.jpg",
                                     mime: String = "image/jpeg") async throws -> T {
        var req = request(path, method: "POST")
        req.timeoutInterval = 90
        let boundary = "oxion-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var b = Data()
        for (k, v) in fields {
            b.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8))
        }
        // крошечная копия фото (32 px): в ленте и чатах её показывают размытой, пока грузится оригинал
        if mime.hasPrefix("image/"), let lq = lqip(data) {
            b.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"lqip\"; filename=\"lq.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
            b.append(lq)
            b.append(Data("\r\n".utf8))
        }
        b.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(filename)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        b.append(data)
        b.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = b
        return try await send(req)
    }

    /// 32 px JPEG ≈ 1 КБ
    static func lqip(_ data: Data) -> Data? {
        guard let img = UIImage(data: data), img.size.width > 0 else { return nil }
        let k = 32 / max(img.size.width, img.size.height)
        let size = CGSize(width: max(1, (img.size.width * k).rounded()), height: max(1, (img.size.height * k).rounded()))
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.5)
    }

    /// ошибки, при которых виноват адрес, а не интернет у человека
    static func hostProblem(_ e: URLError) -> Bool {
        [.cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .secureConnectionFailed, .serverCertificateUntrusted,
         .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .timedOut].contains(e.code)
    }

    /// частые служебные запросы полоску загрузки не показывают
    private static func quiet(_ req: URLRequest) -> Bool {
        if req.httpMethod == "GET" { return true }
        let p = req.url?.path ?? ""
        return p.range(of: "/(read|typing|seen|views?|ping|presence|like|react|reaction|heartbeat|log|traffic|push|voip|pin|metrics|live)", options: .regularExpression) != nil
    }

    private static func send<T: Decodable>(_ req: URLRequest, consentAsked: Bool = false) async throws -> T {
        let showBar = !quiet(req)
        if showBar { await NetActivity.shared.begin() }
        defer { if showBar { Task { await NetActivity.shared.end() } } }
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: req)
        } catch {
            // адрес не открылся (DNS, блокировка, сертификат) — пробуем следующий адрес сервера и повторяем
            if let e = error as? URLError, Self.hostProblem(e), let u = req.url, AppSettings.failover(from: u.host),
               var c = URLComponents(url: u, resolvingAgainstBaseURL: false), let nh = AppSettings.serverURL.host {
                c.host = nh
                var r2 = req
                r2.url = c.url
                return try await send(r2, consentAsked: consentAsked)
            }
            throw APIError(message: "Нет связи с сервером. Проверьте интернет или включите VPN.", status: 0)
        }
        let (data, resp) = result
        Traffic.add(data.count + (req.httpBody?.count ?? 0) + 400, .api)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0

        if status >= 400 || status == 0 {
            let msg = (try? decoder.decode(ErrorBody.self, from: data))?.error ?? "Ошибка сервера (\(status))"
            // ИИ-функция без согласия: спрашиваем разрешение и повторяем запрос один раз
            if status == 428, msg == "AI_CONSENT_REQUIRED" {
                if !consentAsked, await AIConsent.ask() { return try await send(req, consentAsked: true) }
                throw APIError(message: "ИИ-функции выключены: нужно ваше согласие на передачу данных ИИ-провайдеру. Включить — Профиль → Настройки → ИИ и данные.", status: status)
            }
            if status == 401 {
                await MainActor.run {
                    NotificationCenter.default.post(name: .oxionUnauthorized, object: nil)
                }
            }
            throw APIError(message: msg, status: status)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError(message: "Не удалось прочитать ответ сервера", status: status)
        }
    }

    /// Сервер отдаёт ссылки на фото вида /media/...; превращаем в полный адрес.
    static func media(_ s: String?) -> URL? {
        guard let s, !s.isEmpty else { return nil }
        if s.hasPrefix("http") { return URL(string: s) }
        return URL(string: s, relativeTo: AppSettings.serverURL)?.absoluteURL
    }

    static func page(_ path: String) -> URL {
        AppSettings.serverURL.appendingPathComponent(path)
    }

    /// Сжимаем фото перед отправкой: не больше 2000 px по длинной стороне, JPEG.
    static func jpeg(_ image: UIImage, maxSide: CGFloat = 2000) -> Data? {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return img.jpegData(compressionQuality: 0.82)
    }
}


/// Сколько «заметных» запросов сейчас идёт (отправка, сохранение, загрузка файла) — для полоски наверху
@MainActor @Observable
final class NetActivity {
    static let shared = NetActivity()
    private(set) var count = 0
    /// полоску показываем, только если запрос идёт дольше 250 мс — быстрые не мигают
    private(set) var visible = false
    private var gen = 0

    func begin() {
        count += 1
        gen += 1
        let g = gen
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            if count > 0 && g <= gen { visible = true }
        }
    }

    func end() {
        count = max(0, count - 1)
        if count == 0 { visible = false }
    }
}
