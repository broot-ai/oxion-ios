import SwiftUI
import StoreKit

// MARK: - OXION App Clip — лёгкая версия OXION без установки
// Запускается системой iOS по ссылке …/q/<код> (QR-коды OXION) или …/clip/… (старые QR и NFC-метки в залах),
// когда полного OXION на iPhone нет. Сама ничего не «открывает принудительно»: всё решает iOS по App Clip Experience.
// Внутри: демо-тренировка, упражнение, питание OXION FOOD, товар, клуб, тренер и быстрый обзор возможностей.

let clipServer = "https://fit-app.brootai.workers.dev"

@main
struct OxionClipApp: App {
    @State private var router = ClipRouter()

    var body: some Scene {
        WindowGroup {
            ClipRootView()
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(.lime)
                // ссылка, по которой iOS запустила App Clip (камера, NFC, Safari, Сообщения)
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in
                    if let u = a.webpageURL { router.open(u) }
                }
                .onOpenURL { u in router.open(u) }
        }
    }
}

extension Color {
    static let lime = Color(red: 0.698, green: 0.933, blue: 0.216)
    static let onLime = Color(red: 0.059, green: 0.063, blue: 0.071)
    static let oxBg = Color.black
    static let oxCard = Color(red: 0.094, green: 0.098, blue: 0.11)
    static let oxHint = Color(red: 0.54, green: 0.54, blue: 0.51)
}

/// Корневой экран: короткая заставка, затем нужный экран по ссылке
struct ClipRootView: View {
    @Environment(ClipRouter.self) private var router
    @State private var splash = true
    @State private var install = false

    var body: some View {
        ZStack {
            Color.oxBg.ignoresSafeArea()
            NavigationStack {
                ClipContentView()
                    .toolbar(.hidden, for: .navigationBar)
            }
            .opacity(splash ? 0 : 1)
            if splash { ClipSplash().transition(.opacity.combined(with: .scale(scale: 1.08))) }
        }
        .safeAreaInset(edge: .bottom) {
            if !splash {
                Button {
                    router.track("to_app")
                    install = true
                } label: {
                    Label("Установить полный OXION", systemImage: "arrow.down.app.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.glassProminent)
                .tint(.lime)
                .foregroundStyle(Color.onLime)
                .padding(.horizontal, 20).padding(.bottom, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // официальная плашка App Store для установки полной версии (StoreKit)
        .appStoreOverlay(isPresented: $install) { SKOverlay.AppClipConfiguration(position: .bottom) }
        .task {
            // заставка не дольше 0,7 с — данные грузятся параллельно
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation(.smooth(duration: 0.45)) { splash = false }
        }
    }
}

/// Заставка: логотип OXION «пульсирует» лаймовым кольцом
struct ClipSplash: View {
    @State private var on = false
    var body: some View {
        ZStack {
            Circle().stroke(Color.lime.opacity(0.25), lineWidth: 2).frame(width: 150, height: 150)
                .scaleEffect(on ? 1.25 : 0.8).opacity(on ? 0 : 1)
            Circle().fill(Color.lime.opacity(0.12)).frame(width: 110, height: 110).scaleEffect(on ? 1.05 : 0.9)
            Image("ox-logo").resizable().scaledToFit().frame(width: 46, height: 58)
        }
        .overlay(alignment: .bottom) {
            Text("OXION").font(.title3.weight(.heavy)).tracking(4).offset(y: 70)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9).repeatForever(autoreverses: false)) { on = true } }
        .accessibilityLabel("OXION загружается")
    }
}
