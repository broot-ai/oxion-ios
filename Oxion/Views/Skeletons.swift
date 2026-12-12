import SwiftUI

// MARK: - Ощущение скорости
// Скелетоны вместо крутилок: серые формы на месте будущего содержимого с бегущим бликом —
// кажется, что страница вот-вот появится. Полоска загрузки быстро разгоняется и замедляется к концу.

/// Бегущий блик по серым формам (с «Уменьшением движения» — без блика).
/// Рисуется по часам (TimelineView), а не бесконечной анимацией: такая анимация в SwiftUI
/// «прилипает» к соседним изменениям, и скелетон мог не исчезать после загрузки.
struct OxShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                        let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                        GeometryReader { g in
                            LinearGradient(colors: [.clear, .white.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: g.size.width * 0.6)
                                .offset(x: (CGFloat(t) * 2.2 - 1) * g.size.width)
                        }
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func oxShimmer() -> some View { modifier(OxShimmer()) }
}

/// Серый «кирпичик» скелетона
struct Bone: View {
    var w: CGFloat? = nil
    var h: CGFloat = 12
    var r: CGFloat = 6
    var body: some View {
        RoundedRectangle(cornerRadius: r, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .frame(width: w, height: h)
    }
}

/// Лента: аватар, имя, две строки текста, фото
struct FeedSkeleton: View {
    var count = 3
    var body: some View {
        VStack(spacing: 22) {
            ForEach(0..<count, id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(Color.primary.opacity(0.08)).frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Bone(w: 110, h: 13); Bone(w: 34, h: 11) }
                        Bone(h: 11).padding(.trailing, 30)
                        Bone(w: i % 2 == 0 ? 180 : 240, h: 11)
                        if i % 2 == 0 {
                            Bone(h: 220, r: 14).padding(.top, 4)
                        }
                        HStack(spacing: 22) { ForEach(0..<4, id: \.self) { _ in Bone(w: 22, h: 16) } }.padding(.top, 2)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .oxShimmer()
        .accessibilityLabel("Загрузка")
    }
}

/// Список чатов: аватар, имя, последнее сообщение, время
struct ChatListSkeleton: View {
    var count = 8
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: 12) {
                    Circle().fill(Color.primary.opacity(0.08)).frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Bone(w: CGFloat(90 + (i * 37) % 80), h: 14); Spacer(); Bone(w: 34, h: 10) }
                        Bone(w: CGFloat(150 + (i * 53) % 110), h: 11)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
            }
        }
        .oxShimmer()
        .accessibilityLabel("Загрузка чатов")
    }
}

/// Переписка: пузыри слева и справа разной ширины
struct MessagesSkeleton: View {
    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<9, id: \.self) { i in
                let mine = [false, false, true, false, true, true, false, true, false][i]
                HStack {
                    if mine { Spacer(minLength: 60) }
                    Bone(w: CGFloat([150, 210, 120, 240, 180, 90, 200, 160, 130][i]), h: CGFloat([36, 52, 36, 70, 36, 36, 52, 36, 36][i]), r: 18)
                    if !mine { Spacer(minLength: 60) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .oxShimmer()
        .accessibilityLabel("Загрузка сообщений")
    }
}

/// Обычный список-«строки» (настройки, разделы профиля)
struct ListSkeleton: View {
    var count = 6
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)).frame(width: 30, height: 30)
                    Bone(w: CGFloat(120 + (i * 41) % 120), h: 13)
                    Spacer()
                }
                .padding(.horizontal, 16).frame(height: 50)
            }
        }
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .oxShimmer()
        .accessibilityLabel("Загрузка")
    }
}

/// Карточки сеткой (магазин)
struct GridSkeleton: View {
    var count = 6
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
            ForEach(0..<count, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    Bone(h: 150, r: 16)
                    Bone(w: 110, h: 12)
                    Bone(w: 60, h: 14)
                }
            }
        }
        .padding(.horizontal, 16)
        .oxShimmer()
        .accessibilityLabel("Загрузка")
    }
}

/// Карточки тренеров: фото слева, имя, теги
struct CardsSkeleton: View {
    var count = 4
    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<count, id: \.self) { _ in
                HStack(spacing: 12) {
                    Bone(w: 84, h: 84, r: 18)
                    VStack(alignment: .leading, spacing: 9) {
                        Bone(w: 140, h: 15)
                        Bone(w: 90, h: 11)
                        HStack { Bone(w: 56, h: 22, r: 11); Bone(w: 70, h: 22, r: 11) }
                    }
                    Spacer()
                }
                .padding(12)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .oxShimmer()
        .accessibilityLabel("Загрузка")
    }
}

// MARK: - Полоска загрузки: быстро в начале, медленно в конце

/// Тонкая полоска наверху. active — идёт загрузка. Пока ответа нет, полоска «бежит» по кривой,
/// которая быстро доходит до ~70% и дальше только подползает к 95%. Когда всё готово — дотягивается до конца и гаснет.
struct OxLoadBar: View {
    let active: Bool
    /// настоящий прогресс, если он известен (браузер, загрузка файла)
    var real: Double? = nil
    @State private var start = Date()
    @State private var finishing = false
    @State private var visible = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !visible)) { ctx in
            GeometryReader { g in
                Capsule()
                    .fill(Color.lime)
                    .frame(width: g.size.width * value(at: ctx.date), height: 2.5)
                    .shadow(color: Color.lime.opacity(0.6), radius: 3)
            }
        }
        .frame(height: 2.5)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(false)
        .onAppear { if active { begin() } }
        .onChange(of: active) { _, a in a ? begin() : end() }
    }

    private func begin() {
        start = Date()
        finishing = false
        withAnimation(.easeOut(duration: 0.15)) { visible = true }
    }

    private func end() {
        finishing = true
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.easeOut(duration: 0.25)) { visible = false }
        }
    }

    /// 1 − e^(−t/τ): резкий старт, плавное замедление; настоящий прогресс тоже пропускаем через «ускорение»
    private func value(at d: Date) -> CGFloat {
        if finishing { return 1 }
        let t = d.timeIntervalSince(start)
        let fake = 0.95 * (1 - exp(-t / 0.9))
        if let real { return CGFloat(max(fake * 0.5, easeOut(real))) }
        return CGFloat(fake)
    }

    private func easeOut(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 2.2) }
}

// MARK: - Загрузка прямо в кнопке

/// Кнопка с загрузкой внутри: пока идёт действие, текст заменяется крутилкой, ширина не прыгает
struct OxBusyLabel<L: View>: View {
    let busy: Bool
    var tint: Color = .primary
    @ViewBuilder var label: () -> L
    var body: some View {
        ZStack {
            label().opacity(busy ? 0 : 1)
            if busy { ProgressView().tint(tint).transition(.scale.combined(with: .opacity)) }
        }
        .animation(.snappy(duration: 0.2), value: busy)
    }
}
