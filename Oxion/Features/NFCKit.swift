import Foundation
import CoreNFC
import UIKit

// MARK: - Чтение и запись NFC-меток (Core NFC)
//
// Используем NFCTagReaderSession, а не NFCNDEFReaderSession: только она отдаёт UID метки,
// а UID нужен, чтобы сервер отличил оригинал от копии записи. NDEF (ссылку) читаем и пишем
// в той же сессии через протокол NFCNDEFTag.
// Поддерживаются: NTAG 213/215/216 (MIFARE Ultralight), NTAG 424 DNA (ISO 7816), ISO 15693.

struct NFCReadResult {
    let uid: String          // UID в hex, заглавными
    let records: [String]    // ссылки и тексты из NDEF
    let writable: Bool
    let capacity: Int
    let chip: String         // «NTAG / MIFARE», «ISO 7816 (NTAG 424 DNA)» …
}

/// Что сделать, пока метка ещё у телефона
enum NFCStep {
    /// закончить, показать текст в системном окне
    case finish(String)
    /// записать ссылку на метку, затем выполнить `then` (например, подтвердить на сервере)
    case write(String, then: (NFCReadResult) async throws -> String)
}

enum OxNFCError: LocalizedError {
    case unsupported, cancelled, timeout, readOnly, tooSmall, failed(String)

    var errorDescription: String? {
        switch self {
        case .unsupported: return OxNFC.unavailableReason
        case .cancelled: return "Сканирование отменено"
        case .timeout: return "Метку не нашли за отведённое время"
        case .readOnly: return "Метка защищена от записи"
        case .tooSmall: return "На метке не хватает места для записи"
        case .failed(let s): return s
        }
    }
}

final class OxNFC: NSObject, NFCTagReaderSessionDelegate {
    static var available: Bool { NFCTagReaderSession.readingAvailable }

    /// Почему NFC недоступен. Любой iPhone с iOS 26 умеет NFC, поэтому на iPhone причина почти всегда в подписи:
    /// iOS включает NFC только для приложений, подписанных с разрешением «NFC Tag Reading» (платный Apple Developer).
    /// Бесплатный аккаунт и Sideloadly это разрешение не дают — система отвечает «NFC нет».
    static var unavailableReason: String {
        #if targetEnvironment(simulator)
        return "В симуляторе NFC нет — проверьте на iPhone"
        #else
        if UIDevice.current.userInterfaceIdiom != .phone { return "На iPad нет NFC — отметка по метке работает только на iPhone" }
        return "NFC выключен в этой сборке OXION: она подписана без разрешения Apple на NFC (бесплатный аккаунт / Sideloadly). Нужна сборка, подписанная платным аккаунтом Apple Developer. Пока можно отмечаться по QR-пропуску."
        #endif
    }

    private var session: NFCTagReaderSession?
    private var handler: ((NFCReadResult) async throws -> NFCStep)?
    private var cont: CheckedContinuation<NFCReadResult, Error>?
    private var result: NFCReadResult?
    private var busy = false

    /// Запускает системное окно NFC. `handler` вызывается, пока метка прижата к телефону.
    @MainActor
    func run(prompt: String, handler: @escaping (NFCReadResult) async throws -> NFCStep) async throws -> NFCReadResult {
        guard Self.available else { throw OxNFCError.unsupported }
        guard let s = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: .main) else {
            throw OxNFCError.unsupported
        }
        self.handler = handler
        self.result = nil
        self.busy = false
        s.alertMessage = prompt
        session = s
        return try await withCheckedThrowingContinuation { c in
            cont = c
            s.begin()
        }
    }

    private func resume(_ r: Result<NFCReadResult, Error>) {
        guard let c = cont else { return }
        cont = nil
        handler = nil
        c.resume(with: r)
    }

    // MARK: делегат

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        self.session = nil
        if let r = result { resume(.success(r)); return }
        if let e = error as? NFCReaderError {
            switch e.code {
            case .readerSessionInvalidationErrorUserCanceled: resume(.failure(OxNFCError.cancelled)); return
            case .readerSessionInvalidationErrorSessionTimeout: resume(.failure(OxNFCError.timeout)); return
            case .readerSessionInvalidationErrorFirstNDEFTagRead: break
            default: break
            }
        }
        resume(.failure(error is OxNFCError ? error : OxNFCError.failed(error.localizedDescription)))
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard !busy else { return }
        if tags.count > 1 {
            session.alertMessage = "Рядом несколько меток — оставьте одну"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { session.restartPolling() }
            return
        }
        guard let tag = tags.first else { return }
        busy = true
        Task { @MainActor in await self.process(session, tag) }
    }

    @MainActor
    private func process(_ session: NFCTagReaderSession, _ tag: NFCTag) async {
        do {
            try await session.connect(to: tag)
            let uid: Data
            let ndef: NFCNDEFTag
            let chip: String
            switch tag {
            case .miFare(let t):
                uid = t.identifier; ndef = t
                switch t.mifareFamily {
                case .ultralight: chip = "NTAG / MIFARE Ultralight"
                case .desfire: chip = "MIFARE DESFire / NTAG 424"
                case .plus: chip = "MIFARE Plus"
                default: chip = "MIFARE"
                }
            case .iso7816(let t):
                uid = t.identifier; ndef = t; chip = "ISO 7816 (NTAG 424 DNA)"
            case .iso15693(let t):
                uid = t.identifier; ndef = t; chip = "ISO 15693"
            case .feliCa(let t):
                uid = t.currentIDm; ndef = t; chip = "FeliCa"
            @unknown default:
                throw OxNFCError.failed("Этот тип метки не поддерживается")
            }
            let (status, capacity) = try await ndef.queryNDEFStatus()
            var records: [String] = []
            if status != .notSupported, let msg = try? await ndef.readNDEF() {
                records = msg.records.compactMap(Self.text)
            }
            let read = NFCReadResult(uid: uid.map { String(format: "%02X", $0) }.joined(), records: records,
                                     writable: status == .readWrite, capacity: capacity, chip: chip)
            session.alertMessage = "Проверяем метку…"
            guard let handler else { throw OxNFCError.cancelled }
            switch try await handler(read) {
            case .finish(let text):
                result = read
                session.alertMessage = text
                session.invalidate()
            case .write(let link, let then):
                guard status == .readWrite else { throw OxNFCError.readOnly }
                guard let u = URL(string: link), let payload = NFCNDEFPayload.wellKnownTypeURIPayload(url: u) else {
                    throw OxNFCError.failed("Неверная ссылка для записи")
                }
                if capacity > 0, capacity < payload.payload.count + 8 { throw OxNFCError.tooSmall }
                session.alertMessage = "Записываем…"
                try await ndef.writeNDEF(NFCNDEFMessage(records: [payload]))
                let text = try await then(read)
                result = read
                session.alertMessage = text
                session.invalidate()
            }
        } catch {
            let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            session.invalidate(errorMessage: text)
            resume(.failure(error))
        }
    }

    /// Текст NDEF-записи: ссылка или текст
    private static func text(_ r: NFCNDEFPayload) -> String? {
        if let u = r.wellKnownTypeURIPayload() { return u.absoluteString }
        let (t, _) = r.wellKnownTypeTextPayload()
        if let t, !t.isEmpty { return t }
        if r.typeNameFormat == .absoluteURI, let s = String(data: r.payload, encoding: .utf8) { return s }
        return nil
    }
}
