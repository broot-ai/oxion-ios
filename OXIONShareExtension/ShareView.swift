import SwiftUI

/// Компактное окно OXION поверх приложения-источника: что прислали, комментарий, куда отправить.
struct ShareRootView: View {
    @Bindable var model: ShareModel
    @FocusState private var commentFocused: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        attachments
                        if model.phase != .loading, !model.ready.isEmpty {
                            commentField
                            destinations
                        }
                        if case .failed(let msg) = model.phase {
                            Label(msg, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(.orange)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glassEffect(.regular, in: .rect(cornerRadius: 18))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 120)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            if case .done(let text) = model.phase { successOverlay(text) }
        }
        .preferredColorScheme(.dark)
        .tint(Color.oxLime)
        .animation(.smooth(duration: 0.3), value: model.phase)
        .animation(.smooth(duration: 0.25), value: model.action)
    }

    // MARK: шапка

    private var header: some View {
        HStack {
            Button("Отмена") { model.cancel() }
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .glassEffect(.regular.interactive(), in: .capsule)
            Spacer()
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    Circle().fill(Color.oxLime).frame(width: 8, height: 8)
                    Text("OXION").font(.headline.weight(.heavy)).tracking(2)
                }
                Text(subtitle).font(.caption).foregroundStyle(Color.oxHintDark)
                    .contentTransition(.numericText())
            }
            .accessibilityElement(children: .combine)
            Spacer()
            // симметрия с «Отмена»
            Color.clear.frame(width: 82, height: 40)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if model.isLoading { return "Получаем…" }
        let n = model.ready.count
        guard n > 0 else { return "Нет вложений" }
        let s = n % 10 == 1 && n % 100 != 11 ? "вложение" : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "вложения" : "вложений"
        return model.totalBytes > 0 ? "\(n) \(s) · \(model.totalBytes.fileSizeText)" : "\(n) \(s)"
    }

    // MARK: вложения

    @ViewBuilder
    private var attachments: some View {
        if model.entries.count == 1, let e = model.entries.first, e.item?.kind == .link || e.item?.kind == .text {
            bigCard(e)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(model.entries) { e in card(e) }
                }
                .padding(.vertical, 4)
            }
            .scrollClipDisabled()
        }
    }

    private func card(_ e: ShareModel.Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.oxCardDark)
                if let t = e.thumb {
                    Image(uiImage: t).resizable().scaledToFill()
                        .frame(width: 128, height: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else if e.loading {
                    ProgressView().tint(Color.oxLime)
                } else {
                    Image(systemName: e.symbol).font(.system(size: 34, weight: .medium))
                        .foregroundStyle(e.error == nil ? Color.oxLime : .orange)
                }
                if e.item?.kind == .video {
                    Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                        .frame(width: 44, height: 44).glassEffect(.regular, in: .circle)
                }
            }
            .frame(width: 128, height: 128)
            .overlay(alignment: .topTrailing) {
                if e.error != nil {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(.white, .red).padding(8)
                }
            }
            Text(e.title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(e.subtitle).font(.caption2).foregroundStyle(Color.oxHintDark).lineLimit(2)
        }
        .frame(width: 128, alignment: .leading)
        .accessibilityElement(children: .combine)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private func bigCard(_ e: ShareModel.Entry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let t = e.thumb, e.item?.kind == .link {
                Image(uiImage: t).resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 170)
                    .clipped()
            }
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: e.item?.kind == .text ? "text.alignleft" : "link")
                    .font(.headline).foregroundStyle(Color.oxOnLime)
                    .frame(width: 38, height: 38)
                    .background(Color.oxLime, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    if e.loading {
                        ProgressView().tint(Color.oxLime)
                    } else if e.item?.kind == .text {
                        Text(e.item?.text ?? "").font(.callout).lineLimit(8)
                    } else {
                        Text(e.title).font(.headline).lineLimit(2)
                        Text(e.item?.url ?? "").font(.caption).foregroundStyle(Color.oxHintDark).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
        }
        .background(Color.oxCardDark)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: комментарий

    private var commentField: some View {
        TextField("Добавить комментарий", text: $model.comment, axis: .vertical)
            .lineLimit(1...4)
            .focused($commentFocused)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
    }

    // MARK: куда

    private var destinations: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Куда").font(.subheadline.weight(.semibold)).foregroundStyle(Color.oxHintDark).padding(.leading, 4)
            ForEach(model.options) { o in
                let on = model.action == o.action
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    model.action = o.action
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: o.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(on ? Color.oxOnLime : Color.oxLime)
                            .frame(width: 42, height: 42)
                            .background(on ? Color.oxLime : Color.oxLime.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o.title).font(.body.weight(.semibold)).foregroundStyle(.white)
                            Text(o.subtitle).font(.caption).foregroundStyle(Color.oxHintDark).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(on ? Color.oxLime : Color.white.opacity(0.25))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .glassEffect(on ? .regular.tint(Color.oxLime.opacity(0.18)).interactive() : .regular.interactive(), in: .rect(cornerRadius: 20))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            if let o = model.options.first(where: { $0.action == model.action }), o.needsApp {
                Label("Продолжим в OXION: откройте приложение, когда будет удобно — ничего не потеряется.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(Color.oxHintDark)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: низ

    private var bottomBar: some View {
        let busy = model.phase == .saving || model.isLoading
        return Button {
            commentFocused = false
            model.finish()
        } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(Color.oxOnLime) }
                Text(model.isLoading ? "Получаем файлы…" : "Готово").font(.headline)
            }
            .foregroundStyle(Color.oxOnLime)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color.oxLime, in: Capsule())
            .opacity(model.action == nil || model.phase != .ready ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(model.action == nil || model.phase != .ready)
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
        .frame(maxWidth: 620)
    }

    private func successOverlay(_ text: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 74))
                .foregroundStyle(Color.oxOnLime, Color.oxLime)
                .symbolEffect(.bounce, value: text)
            Text(text).font(.headline).multilineTextAlignment(.center).padding(.horizontal, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.88))
        .transition(.opacity.combined(with: .scale(scale: 1.04)))
        .accessibilityAddTraits(.isModal)
    }
}
