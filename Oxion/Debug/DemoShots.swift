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
private struct StoryEditDemo: View {
    let moved: Bool
    @State private var caption = ""
    private var img: UIImage {
        let r = ImageRenderer(content:
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1D3B2A), Color(hex: 0x0B1712)], startPoint: .top, endPoint: .bottom)
                VStack(spacing: 14) {
                    Image(systemName: "figure.strengthtraining.traditional").font(.system(size: 120)).foregroundStyle(Color(hex: 0xB2EE37))
                    Text("Тренировка").font(.system(size: 44, weight: .heavy)).foregroundStyle(.white)
                    Text("5 подходов · 48 мин").font(.title2).foregroundStyle(.white.opacity(0.7))
                }
            }.frame(width: 390, height: 844))
        r.scale = 2
        return r.uiImage ?? UIImage()
    }
    var body: some View {
        StoryEditorView(media: .photo(img), player: nil, caption: $caption,
                        initialMedia: moved ? StoryMediaTransform(offset: CGSize(width: 0.04, height: -0.03), scale: 0.62, angle: -8) : nil,
                        onBack: {}, onNext: { _ in })
            .background(Color.black)
    }
}

private struct SkeletonSwapDemo: View {
    @State private var loading = true
    @State private var items: [Int] = []
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(items, id: \.self) { i in
                        Text("Пост \(i) — загрузился").font(.headline).frame(maxWidth: .infinity, minHeight: 80)
                            .background(Color.lime.opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
                    }
                    if loading { FeedSkeleton(count: items.isEmpty ? 3 : 1) }
                }
                .padding(.horizontal, 16)
            }
            .navigationTitle("Скелетон → содержимое")
        }
        .task {
            try? await Task.sleep(for: .milliseconds(1500))
            withAnimation(.smooth) { items = Array(1...5); loading = false }
        }
    }
}

private struct ProfileHeroDemo: View {
    let y: CGFloat
    @State private var morph = OXIONProfileScrollController()
    @State private var pos = ScrollPosition(edge: .top)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OXProfileHero(morph: morph, url: nil, name: "Verifure Ai", badge: "face.smiling.inverse", onAvatar: {}) {
                        Text("@verifure").foregroundStyle(Color.limeInk)
                    } chips: {
                        Text("Тренер").font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(height: 30)
                            .background(Color.lime.opacity(0.22), in: Capsule())
                        CoinBalanceChip(preset: 9071) {}
                    }
                    VStack(spacing: 0) {
                        ForEach(["Изменить мой профиль", "Твой статус", "План на 4 недели", "Прогресс тела", "Цели", "Рекорды", "Медали", "Челленджи", "Кардио"], id: \.self) { t in
                            HStack { Text(t); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                                .padding(.horizontal, 16).frame(height: 52)
                            Divider().padding(.leading, 16)
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 600)
            }
            .scrollPosition($pos)
            .oxionMorphScroll(morph)
            .background(Color(.systemGroupedBackground))
            .oxProfileChrome()
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button {} label: { Image(systemName: "chevron.left") } } }
            .oxionIslandMorph(morph, url: nil, name: "Verifure Ai", enabled: true)
        }
        .preferredColorScheme(.light)
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            pos.scrollTo(y: y)
        }
    }
}

private struct IslandDemo: View {
    let p: CGFloat
    @State private var ctrl = OXIONProfileScrollController()
    var body: some View {
        ZStack(alignment: .top) {
            Color(white: 0.94).ignoresSafeArea()
            VStack(spacing: 10) {
                Text("progress \(Int(p * 100))%").font(.headline).foregroundStyle(.black).padding(.top, 260)
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 14).fill(Color.white).frame(height: 50)
                }
            }
            .padding(.horizontal, 16)
        }
        .oxionIslandMorph(ctrl, url: nil, name: "Oxion", enabled: true)
        .preferredColorScheme(.light)
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            guard let i = ctrl.island else { return }
            let w = ctrl.screen.width
            ctrl.slot = CGRect(x: (w - 92) / 2, y: i.maxY + ctrl.config.travel * (1 - p), width: 92, height: 92)
        }
    }
}

enum SportDemo {
    static func dec<T: Decodable>(_ j: String) -> T {
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        return try! d.decode(T.self, from: Data(j.utf8))
    }
    @MainActor static func store() -> TodayStore {
        let s = TodayStore()
        let day = RU.dayFormatter.string(from: Date())
        s.stats = dec(#"{"workouts":2,"days_done":[],"today":{"sets":12,"calories":310}}"#)
        let w: WorkoutsResponse = dec(#"{"items":[{"id":1,"date":"\#(day)","title":"Грудь и трицепс","time":"19:00","ex_count":0,"groups":["chest","triceps"]},{"id":2,"date":"2026-12-12","title":"Ноги","ex_count":5},{"id":3,"date":"2026-12-10","title":"Спина и бицепс","ex_count":6}]}"#)
        s.today = w.items.filter { $0.date == day }
        s.recent = w.items.filter { ($0.exCount ?? 0) > 0 }
        s.streak = 4
        s.friends = dec(#"{"me":{"week":2,"goal":3},"friends":[{"id":2,"name":"Максим","week":3,"goal":3,"sets_today":14},{"id":3,"name":"Алина","week":1,"goal":4},{"id":4,"name":"Тимур","week":2,"goal":3,"sets_today":6},{"id":5,"name":"Вика","week":0,"goal":2}],"suggestions":[]}"#)
        s.loaded = true
        return s
    }
    static let sport: ChatSport = dec(#"{"leaders":[{"id":2,"name":"Максим","workouts":4,"sets":62,"volume":8420,"place":1},{"id":1,"name":"Вы","workouts":3,"sets":45,"volume":6100,"place":2,"me":true},{"id":3,"name":"Алина","workouts":2,"sets":30,"volume":2150,"place":3},{"id":4,"name":"Тимур","workouts":1,"sets":12,"volume":900,"place":4}],"live":[{"id":2,"name":"Максим","title":"Спина и бицепс","sets":9,"started_at":\#(Int(Date().timeIntervalSince1970 * 1000) - 27 * 60000)}]}"#)
}

private struct FeedCompactDemo: View {
    let posts: [Post] = SportDemo.dec(#"""
    [{"id":1,"at":\#(Date().timeIntervalSince1970*1000-3600e3),"text":"Сегодня закрыл 100 кг в жиме лёжа! Полгода шёл к этому результату — техника, режим и терпение. Спасибо тренеру за программу 💪","photos":["/media/x.jpg"],"author":{"id":2,"name":"Максим"}},
     {"id":2,"at":\#(Date().timeIntervalSince1970*1000-7200e3),"text":"Набираю группу на утренние пробежки в парке, по вторникам и четвергам в 7:00. Темп комфортный, новичкам рады","author":{"id":3,"name":"Алина · тренер"}},
     {"id":3,"at":\#(Date().timeIntervalSince1970*1000-9e6),"text":"Какой протеин берёте после тренировки? Посоветуйте без сахара","author":{"id":4,"name":"Тимур"}},
     {"id":4,"at":\#(Date().timeIntervalSince1970*1000-2e7),"text":"Челлендж «30 дней планки» — день 12. Уже 2:40!","photos":["/media/y.jpg"],"author":{"id":5,"name":"Вика"}},
     {"id":5,"at":\#(Date().timeIntervalSince1970*1000-3e7),"text":"Разбор техники становой тяги: 5 ошибок, из-за которых болит поясница","author":{"id":6,"name":"Coach Denis"}}]
    """#)
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(posts.enumerated()), id: \.element.id) { i, p in
                    if i == 3 { PinchHintCard {} }
                    CompactPostRow(post: p, onOpen: {}, onUser: { _ in })
                    Divider().padding(.leading, 16)
                }
            }
            .padding(.top, 60)
        }
        .background(Color.oxBg)
    }
}

private struct SportTodayDemo: View {
    @State private var store = SportDemo.store()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Avatar(url: nil, name: "Verifure", size: 50)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Добрый вечер").font(.subheadline).foregroundStyle(Color.oxHint)
                        Text("Verifure").font(.title3.weight(.semibold))
                    }
                    Spacer()
                }
                .padding(.top, 8)
                TodayHeroCard(store: store, onNew: {}, onOpen: { _ in })
                RingsStreakRow(store: store, goal: 3) {}
                WidgetPromoCard(onOpen: {}, onClose: {})
                FriendsTodayStrip(data: store.friends) {}
            }
            .padding(.horizontal, 16)
        }
        .background(Color.oxBg)
    }
}

private struct OnboardingDemo: View {
    let step: Int
    var body: some View { OnboardingGoalFlow(onDone: {}, startStep: step) }
}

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
                case "empty_chats": NavigationStack { EmptyChatsView {}.navigationTitle("Чаты").navigationBarTitleDisplayMode(.inline) }
                case "contacts": NavigationStack { ContactsSyncView() }
                case "settings_hub": NavigationStack { AppSettingsHubView() }
                case "notice": VStack { AppNoticeBanner(notice: AppNotice(id: 1, text: "Технические работы сегодня в 23:00 — до 15 минут", tint: "blue", link: nil)) {}; Spacer() }.padding()
                case "cam", "cam_more":
                    ZStack(alignment: .bottom) {
                        Color(.systemBackground).ignoresSafeArea()
                        ChatCameraCard(onClose: {}, onSend: { _ in }, startExpanded: kind == "cam_more")
                            .frame(height: 520).padding(.horizontal, 8).padding(.bottom, 6)
                    }
                case "story", "story_moved": StoryEditDemo(moved: kind == "story_moved")
                case "island_0", "island_40", "island_55", "island_70", "island_90": IslandDemo(p: CGFloat(Int(kind.dropFirst(7)) ?? 0) / 100)
                case "prof_0", "prof_40", "prof_70", "prof_110": ProfileHeroDemo(y: CGFloat(Int(kind.dropFirst(5)) ?? 0))
                case "summary": ChatSummarySheet(chatId: 1, title: "Максим", demo: Self.summary)
                case "summary_days": SummaryCalendarSheet(chatId: 1, onPick: { _ in }, demoDays: Self.calDays)
                case "pro_coins":
                    VStack(spacing: 16) {
                        OxCoinsCard(height: 300) {
                            HStack(spacing: 10) { GlassObjectView(kind: .gem, size: 46); Text("PRO") }.font(.system(size: 34, weight: .heavy))
                                .padding(.horizontal, 22).padding(.vertical, 10).glassEffect(.regular, in: .capsule)
                        }
                        HStack(spacing: 8) { OxCoin(size: 22); Text("1 250").font(.title2.bold()) }
                        Spacer()
                    }
                    .padding(16).padding(.top, 50).background(Color.oxBg)
                case "coll": Color.oxBg.ignoresSafeArea().sheet(isPresented: .constant(true)) { CollectibleSheet(info: Self.coll) }
                case "coll_offer": CollectibleOfferSheet(info: Self.coll)
                case "coll_chat":
                    ScrollView {
                        VStack(spacing: 14) {
                            UnameOfferBubble(card: Self.offerCard("pending"), mine: false)
                                .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 20))
                            UnameOfferBubble(card: Self.offerCard("accepted"), mine: true)
                                .background(Color.lime.opacity(0.18), in: RoundedRectangle(cornerRadius: 20))
                        }
                        .padding(.top, 70)
                    }
                case "skel_swap": SkeletonSwapDemo()
                case "today": SportTodayDemo()
                case "feed_compact": FeedCompactDemo()
                case "rope": GearRainLoadingView(ropeFirst: true)
                case "hub": WorkoutHubView(demo: SportDemo.store())
                case "chatsport":
                    VStack(spacing: 0) {
                        ChatSportBar(chatId: 1, isChannel: false, preset: SportDemo.sport)
                        Spacer()
                    }
                    .padding(.top, 60)
                    .background(ChatWallpaperBackground())
                case "leaders": Color.oxBg.ignoresSafeArea().sheet(isPresented: .constant(true)) { LeadersSheet(data: SportDemo.sport) }
                case "onboard", "onboard_2", "onboard_3": OnboardingDemo(step: kind == "onboard" ? 0 : (kind == "onboard_2" ? 1 : 2))
                case "widget_howto": WidgetHowToSheet()
                case "splash": SplashView()
                case "resume": ResumeLoadingView()
                case "lock": AppLockOverlay()
                case "nfc_in": NFCScanSheet(demo: Self.scan("in"))
                case "nfc_out": NFCScanSheet(demo: Self.scan("out"))
                case "nfc_bad": NFCScanSheet(demo: Self.scan("blocked"))
                case "visits": NavigationStack { VisitsView(demoJSON: Self.visitsJSON) }
                case "visit": NavigationStack { VisitDetailView(visitId: 1, initial: Self.visitDetail, offline: true) }
                case "nfc_admin": NavigationStack { NFCManagerView(demoJSON: Self.tagsJSON) }
                case "club_visits": NavigationStack { ClubVisitsView(clubId: 1, title: "Iron Gym", demoJSON: Self.clubJSON) }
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

    // ---- NFC и посещения: придуманные данные только для скриншотов ----
    static var nowMs: Int { Int(Date().timeIntervalSince1970 * 1000) }
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d }()

    static func visitJSON(id: Int, inAgoMin: Int, durMin: Int?, wStart: Int?, wDur: Int?, exercises: Bool = false) -> String {
        let inAt = nowMs - inAgoMin * 60_000
        let out = durMin.map { "\(inAt + $0 * 60_000)" } ?? "null"
        var w = "[]"
        if let ws = wStart, let wd = wDur {
            let ex = exercises ? #","exercises":[{"name":"Жим лёжа","type":"wr","unit":"кг","sets":[{"weight":60,"reps":10},{"weight":70,"reps":8},{"weight":75,"reps":6}]},{"name":"Тяга верхнего блока","type":"wr","unit":"кг","sets":[{"weight":55,"reps":12},{"weight":60,"reps":10}]},{"name":"Беговая дорожка","type":"td","unit":"км","sets":[{"duration":900,"distance":2.4}]}]"# : ""
            w = #"[{"id":\#(id),"workout_id":\#(id),"title":"Грудь и спина","started_at":\#(inAt + ws * 60_000),"finished_at":\#(inAt + (ws + wd) * 60_000),"duration_s":\#(wd * 60)\#(ex)}]"#
        }
        let status = durMin == nil ? "active" : "closed"
        let dur = durMin.map { "\($0 * 60)" } ?? "null"
        let ws = wDur.map { "\($0 * 60)" } ?? "null"
        return #"{"id":\#(id),"status":"\#(status)","in_at":\#(inAt),"out_at":\#(out),"duration_s":\#(dur),"club":{"id":1,"name":"Iron Gym"},"place":"Iron Gym","workouts":\#(w),"workout_s":\#(ws)}"#
    }
    static var visitsJSON: String {
        let items = [visitJSON(id: 9, inAgoMin: 38, durMin: nil, wStart: 8, wDur: nil),
                     visitJSON(id: 8, inAgoMin: 60 * 24 + 100, durMin: 100, wStart: 12, wDur: 73),
                     visitJSON(id: 7, inAgoMin: 60 * 72 + 80, durMin: 74, wStart: 5, wDur: 58),
                     visitJSON(id: 6, inAgoMin: 60 * 120 + 90, durMin: 82, wStart: nil, wDur: nil),
                     visitJSON(id: 5, inAgoMin: 60 * 170 + 60, durMin: 61, wStart: 4, wDur: 49)]
        return #"{"items":[\#(items.joined(separator: ","))],"active":\#(items[0]),"stats":{"total":23,"time_s":118800,"avg_s":5160,"week":4,"month":13,"last_at":\#(nowMs - 38 * 60_000),"longest_s":8820,"longest_id":2},"next":null}"#
    }
    static var visitDetail: GymVisit {
        try! decoder.decode(GymVisit.self, from: Data(visitJSON(id: 8, inAgoMin: 60 * 24 + 100, durMin: 100, wStart: 12, wDur: 73, exercises: true).utf8))
    }
    static var coll: CollectibleInfo {
        let j = """
        {"username":"monk","owner":{"id":2,"name":"Максим","photo":null},"mine":false,"price":5050,"acquired_at":1773187200000,
         "fee":0.05,"hours":[6,12,24,48,72],"balance":412500,"my_offer":null,"offers":null}
        """
        return try! JSONDecoder().decode(CollectibleInfo.self, from: Data(j.utf8))
    }
    static func offerCard(_ st: String) -> JSONValue {
        let exp = (Date().timeIntervalSince1970 + 47 * 3600) * 1000
        let j = """
        {"offer_id":0,"username":"monk","amount":300000,"net":285000,"expires_at":\(exp),"status":"\(st)","buyer":"Давид","buyer_id":3,"owner":"Максим","owner_id":2}
        """
        return try! JSONDecoder().decode(JSONValue.self, from: Data(j.utf8))
    }
    static var summary: ChatSummary {
        let f = SummaryDay.iso
        let t = f.string(from: Date()), y = f.string(from: Date().addingTimeInterval(-86400))
        let j = """
        {"id":1,"headline":"Договорились тренироваться вместе по вторникам и четвергам","count":64,"period":"период",
         "notes":[{"msg":5,"text":"Купить протеин и записаться к врачу на понедельник","day":"\(t)","by":"Максим"}],
         "sections":[{"category":"agreements","title":"Договорённости","items":[{"text":"Завтра в 19:00 в зале Iron Gym","msg":3,"day":"\(t)"},{"text":"Максим берёт **пояс** и резинки","msg":4,"day":"\(y)"}]},
                     {"category":"plans","title":"Планы и даты","items":[{"text":"Старт программы на массу — 15 декабря","msg":6,"day":"\(y)"}]},
                     {"category":"questions","title":"Вопросы без ответа","items":[{"text":"Сколько стоит абонемент на 3 месяца?","msg":7,"day":"\(t)"}]}],
         "workouts":[{"title":"Грудь и ноги","minutes":70,"msg":2,"day":"\(y)","date":"\(y)","exercises":[
            {"name":"Жим штанги лёжа","matched":true,"sets":4,"reps":8,"weight":60},
            {"name":"Приседания со штангой","matched":true,"sets":5,"reps":5,"weight":80},
            {"name":"Махи гирей с хлопком","matched":false,"sets":3,"reps":15}]}],
         "text":"","photos":[]}
        """
        return try! JSONDecoder().decode(ChatSummary.self, from: Data(j.utf8))
    }
    static var calDays: [SummaryCalendarSheet.Day] {
        (0..<60).compactMap { i -> SummaryCalendarSheet.Day? in
            guard i % 3 != 1 else { return nil }
            return SummaryCalendarSheet.Day(day: SummaryDay.iso.string(from: Date().addingTimeInterval(-86400 * Double(i))), n: 5 + i, notes: i % 4 == 0 ? 1 : 0, photo: nil)
        }
    }
    static func scan(_ kind: String) -> NFCScanReply {
        let j: String
        switch kind {
        case "in": j = #"{"result":"in","self":true,"visit":\#(visitJSON(id: 9, inAgoMin: 0, durMin: nil, wStart: nil, wDur: nil))}"#
        case "out": j = #"{"result":"out","self":true,"visit":\#(visitJSON(id: 8, inAgoMin: 100, durMin: 100, wStart: 12, wDur: 73))}"#
        default: j = #"{"result":"blocked","reason":"blocked","message":"Метка временно заблокирована"}"#
        }
        return try! decoder.decode(NFCScanReply.self, from: Data(j.utf8))
    }
    static var clubJSON: String {
        let n = nowMs
        func p(_ id: Int, _ name: String) -> String { #"{"id":\#(id),"name":"\#(name)","photo":null}"# }
        var nowParts: [String] = []
        for (id, name, ago) in [(7, "Мария Петрова", 52), (42, "Алексей Смирнов", 38), (15, "Дмитрий Орлов", 11)] {
            let at: Int = n - ago * 60_000
            nowParts.append(#"{"user":\#(p(id, name)),"in_at":\#(at)}"#)
        }
        let now = nowParts.joined(separator: ",")
        struct V { let id: Int; let uid: Int; let name: String; let ago: Int; let dur: Int?; let st: String }
        let rows: [V] = [V(id: 31, uid: 15, name: "Дмитрий Орлов", ago: 11, dur: nil, st: "active"),
                         V(id: 30, uid: 42, name: "Алексей Смирнов", ago: 38, dur: nil, st: "active"),
                         V(id: 29, uid: 7, name: "Мария Петрова", ago: 52, dur: nil, st: "active"),
                         V(id: 28, uid: 12, name: "Игорь Волков", ago: 140, dur: 72, st: "closed"),
                         V(id: 27, uid: 9, name: "Анна Ким", ago: 190, dur: 95, st: "closed"),
                         V(id: 26, uid: 21, name: "Олег Савин", ago: 260, dur: nil, st: "unclosed")]
        var parts: [String] = []
        for v in rows {
            let inAt: Int = n - v.ago * 60_000
            var out = "null", dur = "null"
            if let d = v.dur { out = String(inAt + d * 60_000); dur = String(d * 60) }
            let user: String = p(v.uid, v.name)
            parts.append(#"{"id":\#(v.id),"user":\#(user),"in_at":\#(inAt),"out_at":\#(out),"duration_s":\#(dur),"status":"\#(v.st)","src":"gym_tag"}"#)
        }
        let items = parts.joined(separator: ",")
        return #"{"now_in":[\#(now)],"stats":{"today":14,"week":96,"month":402,"people_month":118,"avg_s":4620},"items":[\#(items)],"tag":{"id":2,"uid":"04C1C1C1C1C1C1","status":"active","status_name":"Активна","secure":false,"last_scan_at":\#(n - 600_000)}}"#
    }

    static var tagsJSON: String {
        let n = nowMs
        return #"""
        {"items":[
        {"id":4,"uid":"04DE5F1EACC040","kind":"user","secure":true,"status":"active","status_name":"Активна","label":"Брелок №12","user":{"id":42,"name":"Алексей Смирнов"},"club":null,"created_at":\#(n - 864_000_000),"last_scan_at":\#(n - 2_280_000),"scans":46,"visits":23},
        {"id":3,"uid":"04A1B2C3D4E5F6","kind":"user","secure":false,"status":"active","status_name":"Активна","label":null,"user":{"id":7,"name":"Мария Петрова"},"club":null,"created_at":\#(n - 1_864_000_000),"last_scan_at":\#(n - 86_400_000),"scans":31,"visits":16},
        {"id":2,"uid":"04C1C1C1C1C1C1","kind":"gym","secure":false,"status":"active","status_name":"Активна","label":"Ресепшен","user":null,"club":{"id":1,"name":"Iron Gym"},"created_at":\#(n - 2_864_000_000),"last_scan_at":\#(n - 600_000),"scans":412,"visits":205},
        {"id":1,"uid":"04B0B0B0B0B0B0","kind":"user","secure":false,"status":"blocked","status_name":"Заблокирована","label":null,"user":{"id":12,"name":"Игорь Волков"},"club":null,"created_at":\#(n - 3_864_000_000),"last_scan_at":\#(n - 604_800_000),"scans":9,"visits":4}
        ],"counts":{"active":3,"blocked":1},"sdm_keys":true}
        """#
    }

    static func verify(ok: Bool) -> PassVerify {
        let j = ok
            ? #"{"ok":true,"user":{"id":7,"name":"Мария Петрова"},"club":{"id":1,"name":"Iron Gym"},"member":{"role":"member"},"checkedIn":true,"already":false,"visitsMonth":12,"canAdd":false}"#
            : #"{"ok":false,"reason":"used","message":"Этот QR уже использован — попросите обновить пропуск","club":{"id":1,"name":"Iron Gym"}}"#
        return try! JSONDecoder().decode(PassVerify.self, from: Data(j.utf8))
    }
}
#endif
