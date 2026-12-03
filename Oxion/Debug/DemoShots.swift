import SwiftUI

/// В релизе — просто главный экран. В отладочной сборке с аргументом `-oxDemo <экран>`
/// показывает экран с придуманными данными: так CI делает скриншоты в симуляторе.
struct DemoSwitch: View {
    var body: some View {
        #if DEBUG
        if let k = UserDefaults.standard.string(forKey: "oxDemo"), !k.isEmpty {
            DemoShotView(kind: k)
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }
}

#if DEBUG
private struct DemoShotView: View {
    let kind: String
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.me == nil {
                Color.black.ignoresSafeArea()
            } else {
                switch kind {
                case "pass": MyCardSheet(start: .pass)
                case "card": MyCardSheet(start: .card)
                case "settings": NavigationStack { CardPassSettingsView() }
                case "gate": PassGateView(demo: Self.verify(ok: true))
                case "gate_bad": PassGateView(demo: Self.verify(ok: false))
                default: RootView()
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            guard model.me == nil else { return }
            if kind != "flat" { TiltDemo.value = CGSize(width: 0.38, height: -0.22) }
            PassStore.shared.demoFill()
            let json = #"{"id":42,"name":"Алексей Смирнов","username":"alex.fit","mode":"client","role":"client"}"#
            model.me = try? JSONDecoder().decode(Me.self, from: Data(json.utf8))
        }
    }

    static func verify(ok: Bool) -> PassVerify {
        let j = ok
            ? #"{"ok":true,"user":{"id":7,"name":"Мария Петрова"},"club":{"id":1,"name":"Iron Gym"},"member":{"role":"member"},"checkedIn":true,"already":false,"visitsMonth":12,"canAdd":false}"#
            : #"{"ok":false,"reason":"used","message":"Этот QR уже использован — попросите обновить пропуск","club":{"id":1,"name":"Iron Gym"}}"#
        return try! JSONDecoder().decode(PassVerify.self, from: Data(j.utf8))
    }
}
#endif
