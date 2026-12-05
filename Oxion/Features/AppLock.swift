import SwiftUI
import UIKit
import LocalAuthentication

// MARK: - Блокировка приложения: Face ID / код-пароль iPhone, автоблокировка, скрытие в переключателе

@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    enum Delay: Int, CaseIterable, Identifiable {
        case now = 0, m1 = 60, m5 = 300, m15 = 900
        var id: Int { rawValue }
        var title: String {
            switch self { case .now: "Сразу"; case .m1: "Через 1 минуту"; case .m5: "Через 5 минут"; case .m15: "Через 15 минут" }
        }
    }

    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "lock.enabled") } }
    var delay: Delay { didSet { UserDefaults.standard.set(delay.rawValue, forKey: "lock.delay") } }
    var hideInSwitcher: Bool { didSet { UserDefaults.standard.set(hideInSwitcher, forKey: "lock.switcher") } }

    /// приложение закрыто замком
    private(set) var locked = false
    /// приложение свёрнуто или в переключателе — показываем заглушку
    private(set) var covered = false

    private var window: UIWindow?
    private var bgAt: Date?
    private var authenticating = false
    private var started = false

    private init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: "lock.enabled")
        delay = Delay(rawValue: d.integer(forKey: "lock.delay")) ?? .now
        hideInSwitcher = d.object(forKey: "lock.switcher") as? Bool ?? false
    }

    static var biometryName: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "код-пароль"
        }
    }

    static var canAuthenticate: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.willDeactivate() }
        }
        nc.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.didEnterBackground() }
        }
        nc.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.didActivate() }
        }
        // холодный запуск
        if enabled && Self.canAuthenticate {
            locked = true
            refresh()
            unlock()
        }
    }

    private func willDeactivate() {
        guard !authenticating else { return }
        if hideInSwitcher || (enabled && delay == .now) {
            covered = true
            refresh()
        }
    }

    private func didEnterBackground() {
        guard !authenticating else { return }
        bgAt = Date()
        if enabled && delay == .now { locked = true }
        if hideInSwitcher || locked { covered = true }
        refresh()
    }

    private func didActivate() {
        guard !authenticating else { return }
        if enabled, !locked, let bg = bgAt, Date().timeIntervalSince(bg) >= Double(delay.rawValue) {
            locked = true
        }
        bgAt = nil
        covered = false
        refresh()
        if locked { unlock() }
    }

    func unlock() {
        guard locked, !authenticating else { return }
        authenticating = true
        Task {
            let ctx = LAContext()
            ctx.localizedCancelTitle = "Отмена"
            let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Разблокировать OXION")) ?? false
            if ok {
                withAnimation(.easeOut(duration: 0.25)) { locked = false; covered = false }
                try? await Task.sleep(for: .seconds(0.3))
                refresh()
            }
            // окно Face ID само вызывает «свернулось/развернулось» — не реагируем на это
            try? await Task.sleep(for: .seconds(0.6))
            authenticating = false
        }
    }

    /// включение замка — только после проверки, что это владелец
    func setEnabled(_ on: Bool) async -> Bool {
        if !on { enabled = false; return true }
        let ctx = LAContext()
        authenticating = true
        defer { Task { try? await Task.sleep(for: .seconds(0.6)); authenticating = false } }
        let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Включить блокировку OXION")) ?? false
        if ok { enabled = true }
        return ok
    }

    private func refresh() {
        let show = locked || covered
        if show && window == nil { attach() }
        guard let window else { return }
        if show {
            window.isHidden = false
            window.layoutIfNeeded()
        } else {
            window.isHidden = true
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }.first { $0.windowLevel == .normal }?.makeKey()
        }
    }

    private func attach() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 10)
        let host = UIHostingController(rootView: AppLockOverlay())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.backgroundColor = .clear
        w.overrideUserInterfaceStyle = OxTheme.current.uiStyle
        window = w
    }
}

// MARK: - Экран замка и заглушка для переключателя приложений

struct AppLockOverlay: View {
    @State private var lock = AppLock.shared

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
            Color.lime.opacity(0.08).ignoresSafeArea()
            VStack(spacing: 18) {
                // родная иконка приложения — та, что сейчас выбрана на экране «Домой»
                Image(AppIconPicker.all.first { $0.id == UIApplication.shared.alternateIconName }?.preview ?? "icon-main")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                    .accessibilityHidden(true)
                Text("OXION").font(.system(size: 26, weight: .black)).tracking(3)
                if lock.locked {
                    Text("Приложение заблокировано").font(.subheadline).foregroundStyle(.secondary)
                    Button { lock.unlock() } label: {
                        Label("Открыть с \(AppLock.biometryName)", systemImage: AppLock.biometryName == "Face ID" ? "faceid" : "lock.open.fill")
                            .font(.headline)
                            .foregroundStyle(Color.onLime)
                            .padding(.horizontal, 22).padding(.vertical, 14)
                            .background(Color.lime, in: Capsule())
                    }
                    .padding(.top, 10)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: lock.locked)
    }
}

// MARK: - Настройки

struct AppLockSettingsView: View {
    @State private var lock = AppLock.shared
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { lock.enabled }, set: { v in
                    busy = true
                    Task {
                        let ok = await lock.setEnabled(v)
                        if ok { Haptic.success() } else { Haptic.error() }
                        busy = false
                    }
                })) {
                    Label("Блокировка \(AppLock.biometryName)", systemImage: AppLock.biometryName == "Face ID" ? "faceid" : "lock.fill")
                }
                .tint(Color.lime)
                .disabled(busy || !AppLock.canAuthenticate)
            } footer: {
                Text(AppLock.canAuthenticate
                     ? "OXION будет открываться только после \(AppLock.biometryName) или код-пароля iPhone."
                     : "На iPhone не задан код-пароль — включите его в «Настройках → Face ID и код-пароль».")
            }

            if lock.enabled {
                Section {
                    Picker("Автоблокировка", selection: $lock.delay) {
                        ForEach(AppLock.Delay.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("Автоблокировка") } footer: {
                    Text("Сколько OXION может быть свёрнут, прежде чем снова попросит \(AppLock.biometryName).")
                }
            }

            Section {
                Toggle(isOn: $lock.hideInSwitcher) {
                    Label("Скрывать в переключателе", systemImage: "rectangle.on.rectangle.slash")
                }
                .tint(Color.lime)
            } footer: {
                Text("Когда вы смахиваете вверх к списку приложений, вместо содержимого OXION видна заглушка с логотипом. Чаты, фото и тренировки не видны посторонним.")
            }
        }
        .navigationTitle("Блокировка")
        .navigationBarTitleDisplayMode(.inline)
    }
}
