import SwiftUI
import UIKit
import UserNotifications

struct ProfileView: View {
    var embedded = false
    @AppStorage("ox.browser.inapp") private var inAppBrowser = true
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var confirmLogout = false
    @State private var notifText = ""
    @State private var editing = false
    @State private var showCard = false
    @State private var avatarStudio = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    /// аватарка ↔ Dynamic Island (Liquid Glass)
    @State private var morph = OXIONProfileScrollController()
    @State private var showCoins = false
    /// поиск по разделам — по кнопке 🔍 сверху, как в Telegram (строка внизу только в режиме поиска)
    @State private var searchMode = false
    @State private var editSheet = false
    @State private var stories = StoriesStore.shared
    @State private var storyViewer: StoryViewerStart?

    var body: some View {
        Group {
            if embedded {
                content
            } else {
                NavigationStack { content }
            }
        }
        .oxionIslandMorph(morph, url: API.media(model.me?.photoUrl), name: model.me?.displayName ?? "",
                          enabled: model.me != nil && query.isEmpty)
    }

    private var myRing: Bool? {
        guard let g = stories.me, !g.stories.isEmpty else { return nil }
        return g.hasUnseen
    }

    /// на этом iPhone есть островок — аватарку рисует эффект, в шапке остаётся только место под неё
    private var islandMorph: Bool { morph.island != nil }

    private var content: some View {
        // ZStack, а не Group: модификаторы Group применяются к каждой ветке отдельно — строка поиска
        // пересоздавалась при первом совпадении, клавиатура закрывалась, и палец попадал в результаты
        ZStack {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                mainList
            } else {
                resultsList
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if searchMode || !query.isEmpty {
                // у строки поиска своя «Отмена» — вторую не добавляем
                OxBottomSearchBar(text: $query, focused: $searchFocused, prompt: "Поиск: видео, тренер, Face ID…")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onChange(of: searchFocused) { _, f in
                        if !f && query.isEmpty { withAnimation(.snappy) { searchMode = false } }
                    }
            }
        }
        .toolbar {
            // как в Telegram: слева QR, справа поиск и «Изм.»
            ToolbarItem(placement: .topBarLeading) {
                Button { showCard = true } label: { Image(systemName: "qrcode").accessibilityLabel("Мой QR-код") }
            }
            ToolbarItem(placement: .principal) {
                // при прокрутке имя становится заголовком
                Text(model.me?.displayName ?? "")
                    .font(.headline)
                    .opacity(morph.titleOpacity)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.snappy) { searchMode = true }
                    Task { try? await Task.sleep(for: .milliseconds(150)); searchFocused = true }
                } label: { Image(systemName: "magnifyingglass").accessibilityLabel("Поиск") }
                Button("Изм.") { editSheet = true }.fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $editSheet) { NavigationStack { EditMyProfileView(asSheet: true) } }
        .fullScreenCover(item: $storyViewer) { StoryViewer(start: $0) }
        .task { if stories.me == nil { await stories.load() } }
            .oxProfileChrome()
            .toolbar(.hidden, for: .tabBar)   // в профиле внизу только строка поиска
            .navigationDestination(isPresented: $showCoins) { CoinsView() }
            .fullScreenCover(isPresented: $avatarStudio) { AvatarStudio() }
            .oxRefreshable { await model.loadMe() }
            .onChange(of: confirmLogout) {
                if confirmLogout {
                    confirmLogout = false
                    OxAlert.confirm(icon: "rectangle.portrait.and.arrow.right", title: "Выйти из аккаунта?", message: "Войти снова можно через Telegram-бота",
                                    action: "Выйти", destructive: true) { Task { await model.logout() } }
                }
            }
            .sheet(isPresented: $editing) {
                EditProfileSheet()
            }
            .fullScreenCover(isPresented: $showCard) { MyCardSheet() }
            .task { await refreshNotifText() }
    }

    private var mainList: some View {
            List {
                if let me = model.me {
                    Section {
                        // шапка как в Telegram: аватарка по центру — при прокрутке она «втекает» в Dynamic Island
                        OXProfileHero(morph: morph, url: API.media(me.photoUrl), name: me.displayName,
                                      ring: myRing,
                                      onAvatar: {
                                          if let g = stories.me, !g.stories.isEmpty { storyViewer = StoryViewerStart(groups: [g], index: 0) }
                                          else { avatarStudio = true }
                                      }) {
                            Text([me.phone.map { EditMyProfileView.prettyPhone($0) }, me.username.flatMap { $0.isEmpty ? nil : "@" + $0 }]
                                    .compactMap { $0 }.joined(separator: " • "))
                                .foregroundStyle(.secondary)
                        } chips: { EmptyView() }
                        .padding(.bottom, 6)
                        .padding(.top, -18)   // меньше воздуха над аватаркой
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    }
                    Section {
                        Button { avatarStudio = true } label: { row("Изменить фотографию", "camera.fill", Color(hex: 0x3478F6)) }
                        nav("Твой статус", "circle.hexagongrid.fill", Color(hex: 0x3FD6C9)) { StatusView() }
                    }
                    Section {
                        nav("Мой профиль", "person.crop.circle.fill", Color(hex: 0xFF3B30)) { ChatPeerProfileView.mine(me) }
                        Button { showCoins = true } label: {
                            HStack(spacing: 14) {
                                OxRowIcon(icon: "flame.fill", tint: Color(hex: 0x8FD61C))
                                Text("Монеты").foregroundStyle(.primary)
                                Text("НОВОЕ").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(Color(hex: 0x3478F6), in: RoundedRectangle(cornerRadius: 5))
                                Spacer()
                                CoinBalanceText()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                Section("Тренировки") {
                    nav("План на 4 недели", "calendar.badge.plus", Color.lime) { ProgramBuilderView() }
                    nav("Прогресс тела", "chart.line.uptrend.xyaxis", Color.lime) { ProgressHubView() }
                    nav("Цели", "target", Color(hex: 0xFF5A4E)) { GoalsView() }
                    nav("Рекорды и достижения", "trophy.fill", Color(hex: 0xF0A030)) { RecordsView() }
                    nav("Медали", "medal.fill", Color(hex: 0xFFB000)) { MedalsView() }
                    nav("Челленджи", "flag.checkered", Color(hex: 0x3FD6C9)) { ChallengesView() }
                    nav("Кардио: бег, ходьба, вело", "figure.run", Color(hex: 0x58F670)) { CardioHubView() }
                    nav("Карта маршрута (GPS)", "map.fill", Color(hex: 0x3FD6C9)) { RunTrackerView() }
                }
                Section("Питание") {
                    nav("Сканер еды", "text.viewfinder", Color(hex: 0x3FD6C9)) { LabelScannerView() }
                    nav("Дневник питания", "fork.knife", Color(hex: 0x58C770)) { FoodDiaryView() }
                }
                Section("Тренер и здоровье") {
                    nav("Мой тренер", "person.crop.circle.badge.checkmark", Color(hex: 0x8E7CFF)) { MyCoachView() }
                    nav("Здоровье", "heart.text.square.fill", Color(hex: 0xFF3B5C)) { HealthView() }
                }
                Section("Рядом и покупки") {
                    Button { model.showMap = true } label: {
                        HStack(spacing: 14) {
                            OxRowIcon(icon: "map.fill", tint: Color(hex: 0x3FD6C9))
                            Text("Карта спортивных мест").foregroundStyle(.primary)
                        }
                    }
                    nav("Рядом", "dot.radiowaves.left.and.right", Color(hex: 0xB2EE37)) { NearbyPeopleView() }
                    nav("Магазин спортпита", "bag.fill", Color(hex: 0xF0A030)) { ShopView() }
                    nav("Мои заказы", "shippingbox.fill", Color(hex: 0x3FD6C9)) { OrdersView() }
                }
                if model.me?.mode == "trainer" || model.me?.hasTrainer == true {
                    Section("Для тренера") {
                        nav("Мои клиенты", "person.2.fill", Color(hex: 0x58F670)) { ClientsView() }
                        nav("Расписание и запись", "calendar", Color(hex: 0x3FD6C9)) { TrainerScheduleView() }
                        nav("PRO-размещение", "crown.fill", Color(hex: 0xF0A030)) { SubscriptionView() }
                    }
                }
                Section {
                    nav("Настройки", "gearshape.fill", Color(hex: 0x8E8E93)) { AppSettingsHubView() }
                    nav("Oxion Premium", "star.circle.fill", Color(hex: 0xFFB000)) { PremiumView() }
                    if model.me?.admin == true {
                        nav("Панель платформы", "shield.lefthalf.filled", Color(hex: 0xFF5A4E)) { PlatformView() }
                    }
                }

                Section("Поддержка") {
                    if let url = supportURL {
                        Button {
                            openURL(url)
                        } label: {
                            Label("Написать в поддержку", systemImage: "paperplane.fill")
                        }
                    }
                    NavigationLink { LegalDocView(doc: .privacy) } label: {
                        Label("Политика конфиденциальности", systemImage: "hand.raised.fill")
                    }
                    NavigationLink { LegalDocView(doc: .terms) } label: {
                        Label("Пользовательское соглашение", systemImage: "doc.text.fill")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        confirmLogout = true
                    } label: {
                        Label("Выйти", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    Button(role: .destructive) {
                        OxAlert.confirm(icon: "person.crop.circle.badge.xmark", title: "Удалить аккаунт?",
                                        message: "Профиль, дневник, питание, данные «Здоровья», фото, публикации, истории и сообщения будут удалены с сервера, вход через Apple будет отозван. Это нельзя отменить.\n\nПодписка App Store (Premium или PRO) не отменяется удалением аккаунта — отмените её в Настройки → Apple ID → Подписки.",
                                        action: "Удалить навсегда", destructive: true) {
                            Task {
                                do {
                                    let _: OK = try await API.call("/me", method: "DELETE")
                                    DeviceLoginKey.remove()
                                    model.logoutLocal()
                                    OxAlert.show(icon: "checkmark.circle.fill", title: "Аккаунт удалён")
                                } catch { OxAlert.error(error.localizedDescription) }
                            }
                        }
                    } label: {
                        Label("Удалить аккаунт", systemImage: "person.crop.circle.badge.xmark")
                    }
                } footer: {
                    Text("Oxion \(AppSettings.version)")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .listSectionSpacing(.compact)
            .oxionMorphScroll(morph)
    }

    // MARK: - Поиск по разделам

    private var resultsList: some View {
        let found = OxSearch.search(query, in: searchItems)
        return List {
            if found.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                        Text("Ничего не нашлось по «\(query)»").font(.headline)
                        Text("Попробуйте другое слово: «видео», «тренер», «вес», «пульс», «тема»…")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section("Найдено: \(found.count)") {
                    ForEach(found) { it in
                        switch it.kind {
                        case .push(let dest):
                            NavigationLink { dest() } label: { OxSearchRow(item: it) }
                        case .run(let act):
                            Button {
                                searchFocused = false
                                act()
                            } label: { OxSearchRow(item: it) }
                        }
                    }
                }
            }
        }
        // клавиатура уходит, только когда человек сам листает результаты
        .scrollDismissesKeyboard(.interactively)
    }

    private var searchItems: [OxSearchItem] {
        let P = "Профиль", T = "Профиль → Тренировки", H = "Профиль → Тренер и здоровье", I = "Профиль → Инструменты",
            M = "Профиль → Музыка и фокус", B = "Профиль → Покупки", S = "Профиль → Настройки", E = "Профиль → Ещё",
            A = "Приложение", K = "Профиль → Поддержка"
        var list: [OxSearchItem] = []
        list.reserveCapacity(64)
            list.append(OxSearchItem("Изменить профиль", P, "pencil", Color.lime, ["имя", "город", "о себе", "био", "описание", "редактировать", "цель в неделю"], run: { editing = true }))
            list.append(OxSearchItem("Аватар и Memoji", P, "face.smiling.inverse", Color.lime, ["memoji", "мимоджи", "аватарка", "фото профиля", "эмодзи", "картинка", "ава"], run: { avatarStudio = true }))
            list.append(OxSearchItem("OXION OS — экосистема Apple", P, "sparkles.rectangle.stack.fill", Color.lime, ["siri", "сири", "виджеты", "часы", "watch", "live activity", "динамический остров", "команды", "shortcuts", "быстрые команды", "apple"], push: { EcosystemView() }))
            list.append(OxSearchItem("Доступы и разрешения", P, "checkmark.shield.fill", Color(hex: 0x0A84FF), ["камера", "микрофон", "геолокация", "фото", "контакты", "bluetooth", "здоровье", "разрешения", "доступ", "приватность"], push: { PermissionsView() }))
            list.append(OxSearchItem("Номер телефона", P, "phone.fill", Color(hex: 0x34A853), ["телефон", "смс", "sms", "номер", "мобильный"], push: { PhoneSettingsView() }))
            list.append(OxSearchItem("Прогресс тела", T, "chart.line.uptrend.xyaxis", Color.lime, ["вес", "замеры", "фото прогресса", "график", "тело", "объемы", "талия", "похудение", "масса"], push: { ProgressHubView() }))
            list.append(OxSearchItem("Фото до и после", T, "photo.on.rectangle.angled", Color.lime, ["до после", "сравнение", "фото", "трансформация"], push: { BeforeAfterView() }))
            list.append(OxSearchItem("Цели", T, "target", Color(hex: 0xFF5A4E), ["цель", "задачи", "план", "мотивация"], push: { GoalsView() }))
            list.append(OxSearchItem("Рекорды и достижения", T, "trophy.fill", Color(hex: 0xF0A030), ["рекорд", "достижения", "награды", "медали", "ачивки", "пр", "максимум"], push: { RecordsView() }))
            list.append(OxSearchItem("Челленджи", T, "flag.checkered", Color(hex: 0x3FD6C9), ["соревнования", "вызов", "марафон", "челлендж"], push: { ChallengesView() }))
            list.append(OxSearchItem("Рядом", T, "dot.radiowaves.left.and.right", Color(hex: 0xB2EE37), ["uwb", "поблизости", "друзья рядом", "nearby", "найти людей", "кто рядом", "радар"], push: { NearbyPeopleView() }))
            list.append(OxSearchItem("Мой тренер", H, "person.crop.circle.badge.checkmark", Color(hex: 0x8E7CFF), ["тренер", "запись", "записаться", "расписание", "занятие", "персональный", "коуч"], push: { MyCoachView() }))
            list.append(OxSearchItem("ИИ-тренер", H, "sparkles", Color(hex: 0x58F670), ["ai", "ии", "нейросеть", "чат бот", "gpt", "план тренировок", "совет", "помощник", "искусственный интеллект"], push: { AICoachView() }))
            list.append(OxSearchItem("Здоровье", H, "heart.text.square.fill", Color(hex: 0xFF3B5C), ["health", "пульс", "шаги", "сон", "калории", "apple health", "давление", "сердце"], push: { HealthView() }))
            list.append(OxSearchItem("Твой статус", I, "circle.hexagongrid.fill", Color(hex: 0x3FD6C9), ["статус", "здоровье", "сон", "оценка", "восстановление", "health"], push: { StatusView() }))
            list.append(OxSearchItem("План на 4 недели", I, "calendar.badge.plus", Color.lime, ["план", "программа", "4 недели", "gym strength", "ии", "тренировки на месяц"], push: { ProgramBuilderView() }))
            list.append(OxSearchItem("Что нового", I, "sparkles.rectangle.stack", Color.lime, ["новое", "обновление", "что нового"], run: { model.sheet = .whatsNew }))
            list.append(OxSearchItem("Карта", I, "map.fill", Color(hex: 0x3FD6C9), ["карта", "залы", "спортзал", "фитнес", "стадион", "бассейн", "спортпит", "магазин", "рядом", "map"], run: { model.showMap = true }))
            list.append(OxSearchItem("Пробежка с GPS", I, "figure.run", Color(hex: 0x58F670), ["бег", "gps", "карта", "маршрут", "run", "кардио", "пробежка", "километры"], push: { CardioHubView() }))
            list.append(OxSearchItem("Дневник питания", I, "fork.knife", Color(hex: 0x58C770), ["питание", "калории", "еда", "кбжу", "рацион"], push: { FoodDiaryView() }))
        list.append(OxSearchItem("Сканер еды", I, "text.viewfinder", Color(hex: 0x3FD6C9), ["калории", "бжу", "еда", "питание", "состав", "сканер", "продукты", "белок"], push: { LabelScannerView() }))
            list.append(OxSearchItem("Будильники", I, "alarm.fill", Color(hex: 0xF0A030), ["будильник", "напоминания", "alarm", "утро", "подъем"], push: { AlarmSettingsView() }))
            list.append(OxSearchItem("Умные устройства", I, "dot.radiowaves.left.and.right", Color(hex: 0x3478F6), ["bluetooth", "блютуз", "пульсометр", "датчик", "часы", "наушники", "гаджеты", "колонка"], push: { DevicePanelView() }))
            list.append(OxSearchItem("Посещения зала по NFC", I, "wave.3.right", Color(hex: 0x3FD6C9), ["nfc", "зал", "отметка", "чекин", "check in", "посещение", "метка", "вход", "выход"], push: { VisitsView() }))
            list.append(OxSearchItem("Тренировка вместе (SharePlay)", I, "shareplay", Color(hex: 0x34C759), ["facetime", "вместе", "совместная тренировка", "видеозвонок", "shareplay", "с другом"], push: { SharePlayView() }))
            list.append(OxSearchItem("Музыка для тренировки", M, "music.note", Color(hex: 0xFF3B5C), ["музыка", "плейлист", "треки", "песни", "apple music", "звук"], push: { WorkoutMusicView() }))
            list.append(OxSearchItem("Не отвлекаться", M, "hourglass", Color(hex: 0x8E7CFF), ["screen time", "экранное время", "фокус", "блокировка приложений", "соцсети", "отвлекаться"], push: { ScreenTimeLockView() }))
            list.append(OxSearchItem("Game Center", M, "gamecontroller.fill", Color(hex: 0x0A84FF), ["игры", "рейтинг", "лидеры", "таблица лидеров", "ачивки"], push: { GameCenterView() }))
            list.append(OxSearchItem("Магазин спортпита", B, "bag.fill", Color(hex: 0xF0A030), ["протеин", "спортпит", "покупки", "магазин", "добавки", "креатин", "витамины", "купить"], push: { ShopView() }))
            list.append(OxSearchItem("Мои заказы", B, "shippingbox.fill", Color(hex: 0x3FD6C9), ["доставка", "заказ", "покупки", "посылка"], push: { OrdersView() }))
            list.append(OxSearchItem("Мой профиль в ленте", E, "person.crop.square.fill", Color(hex: 0x8E7CFF), ["посты", "публикации", "лента", "мои фото", "подписчики"], push: { UserProfileView(userId: model.me?.id ?? 0) }))
            list.append(OxSearchItem("Моя визитка и QR", E, "qrcode", Color.lime, ["qr", "куар", "визитка", "код", "поделиться профилем", "ссылка на профиль"], run: { showCard = true }))
            list.append(OxSearchItem("Пригласить друзей", E, "person.badge.plus", Color.lime, ["контакты", "друзья", "пригласить", "приглашение", "реферал"], push: { ContactsInviteView() }))
            list.append(OxSearchItem("Партнёры и клубы", E, "qrcode.viewfinder", Color(hex: 0xFF9F0A), ["партнёры", "зал", "клуб", "qr", "сканер", "скидки", "пригласить", "компания"], push: { PartnersHubView() }))
            list.append(OxSearchItem("Работа в Oxion", E, "briefcase.fill", Color(hex: 0x3FD6C9), ["вакансии", "работа", "карьера", "стать тренером"], push: { WorkView() }))
            list.append(OxSearchItem("Настройки", S, "gearshape.fill", Color(hex: 0x8E8E93), ["настройки", "параметры", "уведомления", "оформление", "тема"], push: { AppSettingsHubView() }))
        list.append(OxSearchItem("Медали", S, "medal.fill", Color(hex: 0xFFB000), ["медали", "достижения", "награды", "ачивки", "game center"], push: { MedalsView() }))
        list.append(OxSearchItem("Изменить мой профиль", S, "person.crop.circle.badge.pencil", Color.lime, ["профиль", "аватар", "имя", "телефон", "номер"], push: { EditMyProfileView() }))
        list.append(OxSearchItem("Oxion Premium", S, "star.circle.fill", Color(hex: 0xFFB000), ["премиум", "подписка", "подарок", "подарить", "premium"], push: { PremiumView() }))
        list.append(OxSearchItem("Конфиденциальность и безопасность", S, "hand.raised.fill", Color(hex: 0x3B8CF5), ["откровенные", "деликатный", "камера", "геопозиция", "приватность", "безопасность"], push: { SafetyView() }))
        list.append(OxSearchItem("Сообщения", S, "bubble.left.and.bubble.right.fill", Color(hex: 0x34C759), ["запросы", "кто может писать", "сообщения", "незнакомцы", "спам", "директ"], push: { MessageSettingsView() }))
        list.append(OxSearchItem("Визитка и пропуск", S, "wallet.pass.fill", Color(hex: 0x30C46A), ["пропуск", "визитка", "встряхнуть", "тряска", "вход в зал", "qr"], push: { CardPassSettingsView() }))
        list.append(OxSearchItem("Уведомления", S, "bell.badge.fill", Color(hex: 0xFF5A4E), ["push", "пуши", "оповещения", "уведомления"], push: { NotificationSettingsView() }))
            list.append(OxSearchItem("Умные уведомления", S, "bell.and.waves.left.and.right", Color(hex: 0xFF5A4E), ["напоминания", "умные", "уведомления"], push: { SmartNotifySettingsView() }))
            list.append(OxSearchItem("Звонки", S, "phone.fill", Color(hex: 0x34C759), ["звонки", "callkit", "интеграция", "история вызовов", "экран блокировки"], push: { CallSettingsView() }))
            list.append(OxSearchItem("Блокировка и Face ID", S, "lock.fill", Color(hex: 0x34C759), ["блокировка", "автоблокировка", "face id", "код", "пароль", "переключатель", "скрыть", "приватность"], push: { AppLockSettingsView() }))
            list.append(OxSearchItem("Хранилище OXION", S, "tray.full.fill", Color(hex: 0x30B0C7), ["хранилище", "файлы", "галерея", "документы", "поделиться", "pdf", "видео", "сохранённое"], push: { LibraryView() }))
            list.append(OxSearchItem("ИИ и данные", S, "sparkles.rectangle.stack.fill", Color(hex: 0x9B5CFF), ["ии", "искусственный интеллект", "согласие", "данные", "нейросеть", "здоровье ии"], push: { AIConsentSettingsView() }))
            list.append(OxSearchItem("ИИ-ассистенты (MCP)", S, "sparkles", Color(hex: 0x8E5CF7), ["ии", "mcp", "claude", "chatgpt", "ассистент", "нейросеть", "cursor", "подключить"], push: { McpSettingsView() }))
            list.append(OxSearchItem("Оформление", S, "paintbrush.fill", Color(hex: 0x8E7CFF), ["тема", "темная", "светлая", "иконка приложения", "шрифт", "размер текста", "пузыри", "цвет"], push: { AppearanceSettingsView() }))
            list.append(OxSearchItem("Обои чата", S, "photo.artframe", Color(hex: 0x8E7CFF), ["обои", "фон чата", "wallpaper", "узор"], push: { ChatWallpaperSettingsView() }))
            list.append(OxSearchItem("Анимации", S, "wand.and.stars", Color(hex: 0x8E7CFF), ["анимации", "эффекты", "плавность", "конфетти"], push: { AnimationSettingsView() }))
            list.append(OxSearchItem("Вибрация", S, "iphone.radiowaves.left.and.right", Color(hex: 0x8E7CFF), ["вибрация", "тактильный отклик", "haptic", "вибро"], push: { HapticsSettingsView() }))
            list.append(OxSearchItem("Энергосбережение", S, "battery.50percent", Color(hex: 0xF0A030), ["батарея", "аккумулятор", "энергия", "заряд", "экономия"], push: { EnergySettingsView() }))
            list.append(OxSearchItem("Данные и память", S, "internaldrive.fill", Color(hex: 0x3478F6), ["кэш", "память", "трафик", "автозагрузка", "хранилище", "очистить", "мобильный интернет"], push: { DataStorageView() }))
            list.append(OxSearchItem("Команды Siri", S, "mic.fill", Color(hex: 0x8E7CFF), ["siri", "сири", "голос", "голосовые команды", "фразы"], push: { SiriHelpView() }))
            list.append(OxSearchItem("Настройки Oxion в iPhone", S, "gearshape.fill", Color(hex: 0x8E8E93), ["звуки", "звук", "вибрация", "настройки", "лента при запуске", "системные"], run: { openSettings() }))
            list.append(OxSearchItem("Политика конфиденциальности", K, "hand.raised.fill", Color(hex: 0x0A84FF), ["конфиденциальность", "данные", "privacy", "персональные данные"], push: { LegalDocView(doc: .privacy) }))
            list.append(OxSearchItem("Пользовательское соглашение", K, "doc.text.fill", Color(hex: 0x0A84FF), ["правила", "условия", "terms", "соглашение", "оферта"], push: { LegalDocView(doc: .terms) }))
            list.append(OxSearchItem("Ключи входа · \(Biometry.name)", P, Biometry.icon, Color(hex: 0x34C759), ["face id", "фейс айди", "touch id", "отпечаток", "passkey", "пасскей", "пароль", "вход", "безопасность", "ключ"], push: { LoginKeysView() }))
            list.append(OxSearchItem("Выйти", P, "rectangle.portrait.and.arrow.right", Color(hex: 0xFF5A4E), ["выход", "logout", "сменить аккаунт"], run: { confirmLogout = true }))
            // разделы вне профиля
            list.append(OxSearchItem("Каталог упражнений с видео", "Упражнения", "play.rectangle.on.rectangle.fill", Color.lime, ["видео", "видос", "ролики", "техника", "workoutdb", "анимация", "гиф", "как делать"], push: { WorkoutDBCatalogView() }))
            list.append(OxSearchItem("Упражнения", A, "dumbbell.fill", Color.lime, ["справочник", "упражнения", "техника", "мои упражнения"], push: { ExercisesView() }))
            list.append(OxSearchItem("OXION BODY 3D", A, "figure.stand", Color.lime, ["3d", "мышцы", "анатомия", "ar", "дополненная реальность", "тело", "фигура", "что качать", "body tracking", "движение"], run: { model.showMuscles = true }))
            list.append(OxSearchItem("Тренер-камера (считает повторы)", A, "camera.viewfinder", Color(hex: 0x58F670), ["камера", "видео", "повторы", "распознавание", "vision", "техника", "компьютерное зрение"], run: { model.handle(route: "vision") }))
            list.append(OxSearchItem("Дневник тренировок", A, "book.closed.fill", Color.lime, ["дневник", "тренировки", "история", "журнал", "календарь", "подходы"], run: { model.handle(route: "diary") }))
            list.append(OxSearchItem("Чаты", A, "bubble.left.and.right.fill", Color(hex: 0x0A84FF), ["сообщения", "переписка", "голосовые", "кружки", "видеосообщения", "видео сообщения", "написать"], run: { model.handle(route: "chats") }))
            list.append(OxSearchItem("Лента", A, "square.stack.fill", Color(hex: 0xFF3B5C), ["посты", "публикации", "видео", "рилсы", "новости", "фото"], run: { model.handle(route: "feed") }))
            list.append(OxSearchItem("Найти тренера", A, "person.2.fill", Color(hex: 0x8E7CFF), ["тренеры", "каталог тренеров", "найти тренера", "персональный тренер"], run: { model.handle(route: "trainers") }))
            list.append(OxSearchItem("Избранные тренеры", A, "heart.fill", Color(hex: 0xFF3B5C), ["избранное", "сохраненные", "лайк"], run: { model.handle(route: "favorites") }))
            list.append(OxSearchItem("Активность", A, "bell.fill", Color(hex: 0xF0A030), ["лайки", "комментарии", "подписчики", "активность", "реакции"], push: { ActivityView() }))
        if let url = supportURL {
            list.append(OxSearchItem("Написать в поддержку", K, "paperplane.fill", Color(hex: 0x0A84FF), ["поддержка", "помощь", "вопрос", "проблема", "ошибка", "баг", "support"], run: { openURL(url) }))
        }
        if model.me?.mode == "trainer" || model.me?.hasTrainer == true {
            let R = "Профиль → Для тренера"
                list.append(OxSearchItem("Моя анкета тренера", R, "person.text.rectangle.fill", Color.lime, ["анкета", "резюме", "услуги", "цены", "стоимость"], push: { TrainerEditView() }))
                list.append(OxSearchItem("Мои клиенты", R, "person.2.fill", Color(hex: 0x58F670), ["клиенты", "ученики", "подопечные"], push: { ClientsView() }))
                list.append(OxSearchItem("Расписание и запись", R, "calendar", Color(hex: 0x3FD6C9), ["расписание", "окна", "слоты", "запись", "календарь"], push: { TrainerScheduleView() }))
                list.append(OxSearchItem("PRO-размещение", R, "crown.fill", Color(hex: 0xF0A030), ["pro", "про", "подписка", "оплата", "продвижение", "семейный доступ"], push: { SubscriptionView() }))
        }
        if model.me?.admin == true {
            list.append(OxSearchItem("Панель платформы", E, "shield.lefthalf.filled", Color(hex: 0xFF5A4E), ["админ", "admin", "модерация", "платформа"], push: { PlatformView() }))
        }
        return list
    }

    private func row(_ title: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            OxRowIcon(icon: icon, tint: tint)
            Text(title).foregroundStyle(.primary)
        }
    }

    private func nav<D: View>(_ title: String, _ icon: String, _ tint: Color, @ViewBuilder dest: @escaping () -> D) -> some View {
        NavigationLink {
            dest()
        } label: {
            row(title, icon, tint)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private var supportURL: URL? {
        guard let s = model.meta?.supportTg, !s.isEmpty else { return nil }
        return URL(string: "https://t.me/\(s.replacingOccurrences(of: "@", with: ""))")
    }

    private func askNotifications() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            await refreshNotifText()
        } else if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }

    private func refreshNotifText() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        switch s.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            notifText = "Разрешены. Пуши с сервера заработают после подключения аккаунта разработчика Apple."
        case .denied:
            notifText = "Запрещены. Нажмите, чтобы открыть настройки и разрешить."
        default:
            notifText = ""
        }
    }
}


struct EditProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var city = ""
    @State private var weekGoal = 3
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Имя") {
                    TextField("Как вас зовут", text: $name)
                }
                Section("Город") {
                    if let cities = model.meta?.cities, !cities.isEmpty {
                        Picker("Город", selection: $city) {
                            ForEach(cities, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    } else {
                        Text(city.isEmpty ? "не указан" : city)
                    }
                }
                Section("Цель") {
                    Stepper("\(weekGoal) \(RU.plural(weekGoal, "тренировка", "тренировки", "тренировок")) в неделю",
                            value: $weekGoal, in: 1...7)
                }
                if let errorText {
                    Text(errorText).foregroundStyle(.red)
                }
            }
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }
                        .disabled(saving)
                }
            }
            .onAppear {
                name = model.me?.displayName ?? ""
                city = model.me?.city ?? ""
                weekGoal = model.me?.weekGoal ?? 3
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var body: [String: Any] = ["week_goal": weekGoal]
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty && n != model.me?.displayName { body["name"] = n }
        if !city.isEmpty && city != model.me?.city { body["city"] = city }
        do {
            let _: OK = try await API.call("/me", method: "PATCH", body: body)
            await model.loadMe()
            Haptic.success()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}


// MARK: - «Изменить мой профиль»: всё, что касается профиля

// MARK: - «Настройки»: всё, что не про тренировки

struct AppSettingsHubView: View {
    @AppStorage("ox.browser.inapp") private var inAppBrowser = true
    @AppStorage("haptic_level") private var hapticLevel = "normal"
    @AppStorage("sounds") private var sounds = true
    @AppStorage("autoload_photos") private var autoload = true
    @AppStorage("start_feed") private var startFeed = "foryou"
    @Environment(\.openURL) private var openURL

    var body: some View {
        // всё разложено по смыслу, как в «Настройках» iPhone: сначала частое, внизу — редкое
        List {
            Section {
                link("Уведомления", "bell.badge.fill", Color(hex: 0xFF5A4E)) { NotificationSettingsView() }
                link("Сообщения и контакты", "bubble.left.and.bubble.right.fill", Color(hex: 0x34C759)) { MessageSettingsView() }
                link("Звонки", "phone.fill", Color(hex: 0x34C759)) { CallSettingsView() }
                link("Язык · Language", "globe", Color(hex: 0x3FD6C9)) { LanguageSettingsView() }
            } header: { Text("Основные") }

            Section {
                link("Оформление", "paintbrush.fill", Color(hex: 0x8E7CFF)) { AppearanceSettingsView() }
                link("Визитка и пропуск", "wallet.pass.fill", Color(hex: 0x30C46A)) { CardPassSettingsView() }
                link("Кольцевая подсветка", "lightbulb.max.fill", Color(hex: 0xF5C04A)) { EdgeLightSettingsView() }
                Picker(selection: $hapticLevel) {
                    Text("Выкл.").tag("off"); Text("Мягкая").tag("soft"); Text("Обычная").tag("normal"); Text("Сильная").tag("strong")
                } label: {
                    HStack(spacing: 14) { OxRowIcon(icon: "iphone.radiowaves.left.and.right", tint: Color(hex: 0xFF9F0A)); Text("Вибрация") }
                }
                Toggle(isOn: $sounds) {
                    HStack(spacing: 14) { OxRowIcon(icon: "speaker.wave.2.fill", tint: Color(hex: 0xFF3B5C)); Text("Звуки") }
                }
                .tint(Color.lime)
            } header: { Text("Внешний вид и отклик") }

            Section {
                link("Блокировка и \(Biometry.name)", "lock.fill", Color(hex: 0x34C759)) { AppLockSettingsView() }
                link("Ключи входа · \(Biometry.name)", Biometry.icon, Color(hex: 0x58C770)) { LoginKeysView() }
                link("Конфиденциальность", "hand.raised.fill", Color(hex: 0x3B8CF5)) { SafetyView() }
                link("Доступы и разрешения", "checkmark.shield.fill", Color(hex: 0x0A84FF)) { PermissionsView() }
                link("ИИ и данные", "sparkles.rectangle.stack.fill", Color(hex: 0x9B5CFF)) { AIConsentSettingsView() }
            } header: { Text("Безопасность и приватность") }

            Section {
                Picker(selection: $startFeed) {
                    Text("Для вас").tag("foryou"); Text("Подписки").tag("following"); Text("Мой город").tag("city")
                } label: {
                    HStack(spacing: 14) { OxRowIcon(icon: "rectangle.stack.fill", tint: Color(hex: 0x3FD6C9)); Text("Лента при запуске") }
                }
                Toggle(isOn: $autoload) {
                    HStack(spacing: 14) { OxRowIcon(icon: "photo.fill", tint: Color(hex: 0x34C759)); Text("Автозагрузка фото") }
                }
                .tint(Color.lime)
                Toggle(isOn: $inAppBrowser) {
                    HStack(spacing: 14) { OxRowIcon(icon: "safari.fill", tint: Color(hex: 0x3478F6)); Text("Открывать ссылки в OXION") }
                }
                .tint(Color.lime)
            } header: { Text("Лента и ссылки") }

            Section {
                link("Данные и память", "internaldrive.fill", Color(hex: 0x3478F6)) { DataStorageView() }
                link("Хранилище OXION", "tray.full.fill", Color(hex: 0x30B0C7)) { LibraryView() }
                link("Энергосбережение", "battery.50percent", Color(hex: 0xF0A030)) { EnergySettingsView() }
            } header: { Text("Данные и батарея") }

            Section {
                link("Будильники", "alarm.fill", Color(hex: 0xF0A030)) { AlarmSettingsView() }
                link("Музыка для тренировки", "music.note", Color(hex: 0xFF3B5C)) { WorkoutMusicView() }
                link("Не отвлекаться", "hourglass", Color(hex: 0x8E7CFF)) { ScreenTimeLockView() }
            } header: { Text("Тренировки") }

            Section {
                link("OXION OS — экосистема Apple", "sparkles.rectangle.stack.fill", Color.lime) { EcosystemView() }
                link("Умные устройства", "dot.radiowaves.left.and.right", Color(hex: 0x3478F6)) { DevicePanelView() }
                link("Game Center", "gamecontroller.fill", Color(hex: 0x0A84FF)) { GameCenterView() }
                link("ИИ-ассистенты (MCP)", "sparkles", Color(hex: 0x8E5CF7)) { McpSettingsView() }
            } header: { Text("Устройства и подключения") }

            Section {
                link("Партнёры и клубы", "qrcode.viewfinder", Color(hex: 0xFF9F0A)) { PartnersHubView() }
                link("Работа в OXION", "briefcase.fill", Color(hex: 0x3FD6C9)) { WorkView() }
                link("О OXION", "flame.fill", Color.lime) { AboutOxionView() }
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    HStack(spacing: 14) {
                        OxRowIcon(icon: "gearshape.fill", tint: Color(hex: 0x8E8E93))
                        Text("Настройки OXION в iPhone").foregroundStyle(.primary)
                    }
                }
            } header: { Text("Ещё") } footer: {
                Text("Вибрация, звуки и лента теперь меняются прямо здесь. В «Настройках» iPhone остались те же переключатели — они синхронизированы.")
            }
        }
        .navigationTitle("Настройки")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link<D: View>(_ t: String, _ icon: String, _ c: Color, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d() } label: {
            HStack(spacing: 14) {
                OxRowIcon(icon: icon, tint: c)
                Text(t)
            }
        }
    }
}
