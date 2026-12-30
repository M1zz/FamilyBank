//
//  ParentModeView.swift
//  쑥쑥용돈
//
//  부모 모드: PIN 잠금 뒤에서 용돈 지급, 구성원/상품/설정 관리
//

import SwiftUI
import SwiftData
import AppIntents
import LeeoKit

// MARK: - 응원 부탁의 순간

/// 용돈을 이만큼 건넸을 때 응원을 부탁한다. 큰 것부터.
enum FamilyBankTipMoments {
    static let allowances = [100, 50, 20]

    static func reached(allowances total: Int) -> [LeeoTipMoment] {
        allowances.filter { total >= $0 }.map { threshold in
            LeeoTipMoment(id: "allowance.\(threshold)",
                          message: String(localized: "지금까지 용돈을 \(total)번 건넸어요",
                                          comment: "Tip ask card (parent mode): how many times the parent has given allowance"))
        }
    }
}

// MARK: - 부모 대시보드 (액션 탭 > 은행 설정에서 진입)

struct ParentDashboardView: View {
    @Bindable var settings: FamilySettings
    let onLock: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \FamilyMember.createdAt) private var members: [FamilyMember]
    @Query(sort: \InvestProduct.createdAt) private var products: [InvestProduct]
    @Query(sort: \HouseholdItem.createdAt) private var storeItems: [HouseholdItem]
    /// 부모가 건넨 용돈 기록(`TxKind.allowance`). 응원 부탁의 숫자로 쓴다.
    @Query(filter: #Predicate<MoneyTransaction> { $0.kindRaw == "용돈" }) private var allowances: [MoneyTransaction]

    @State private var showAddProduct = false
    @State private var showResetConfirm = false
    @State private var newPIN = ""

    @State private var purchases = PurchaseManager.shared
    /// 잠긴 자리를 눌렀을 때 띄울 페이월 (그 기능의 칸을 앞에).
    @State private var paywallFeature: ProFeature?
    @State private var showPlans = false
    /// 첫 이자 카드에서 연 요금제 (→ FirstInterestNudge).
    @State private var showInterestPlans = false
    @State private var showLifetimePlans = false
    @State private var showGraduation = false
    @State private var managingSubscription = false
    @State private var showGiftSupport = false

    /// 환율 예시에 쓰는 실제 가격 — 번역 문장에 적힌 숫자와 같아야 한다(한 · 일 · 인니 · 베트남어는 1,000, 나머지는 100).
    private var exampleAmount: Int {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        return ["ko", "ja", "id", "vi"].contains(language) ? 1000 : 100
    }

    var body: some View {
        Form {
            // 요금제 · 구독 관리. 설정 화면에서 Pro 묶음은 언제나 맨 위다.
            planSection

            // 용돈을 건네고 돌아온 자리. 쌓인 횟수가 숫자로 보일 때만, 드물게 응원을 부탁한다(부모만 보는 화면).
            // 응원 부탁은 이미 Pro 를 가진 가족에게만.
            if purchases.tier == .pro, let tipJar = FamilyBankSpec.tipJar {
                LeeoTipAskSlot<FamilyBankSpec>(tipJar: tipJar,
                                               reached: FamilyBankTipMoments.reached(allowances: allowances.count))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            // 첫 이자가 붙은 주에 한 번, 닫기 쉬운 작은 카드로.
            FirstInterestNudge { showInterestPlans = true }

            // 구성원 관리
            Section("👨‍👩‍👧‍👦 가족 구성원") {
                ForEach(members) { member in
                    HStack {
                        Text(member.emoji)
                            .accessibilityHidden(true)
                        Text(member.name)
                        Spacer()
                        Text(LocalizedStringKey(member.role.rawValue))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        context.delete(members[i])
                    }
                    try? context.save()
                }
            }

            // 아이마다 자동 용돈과 저축 목표 (Pro)
            if members.contains(where: \.isChild) {
                Section("🎯 자동 용돈 · 저축 목표") {
                    ForEach(members.filter(\.isChild)) { child in
                        if purchases.allows(.autoAllowance) {
                            NavigationLink { KidPlanView(member: child, settings: settings) } label: { KidPlanRow(member: child) }
                        } else {
                            Button { paywallFeature = .autoAllowance } label: {
                                HStack {
                                    KidPlanRow(member: child)
                                    ProLockBadge(feature: .autoAllowance)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 투자 상품 관리
            Section("📈 투자 상품") {
                ForEach(products) { product in
                    HStack {
                        Text(product.emoji)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(product.displayName)
                                .font(.subheadline)
                            Text("\(product.price.comma) · \(product.riskLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(isOn: Binding(
                            get: { product.isActive },
                            set: { product.isActive = $0; try? context.save() }
                        )) {
                            Text(product.displayName)
                        }
                        .labelsHidden()
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        context.delete(products[i])
                    }
                    try? context.save()
                }
                Button {
                    if purchases.allows(.customInvest) { showAddProduct = true } else { paywallFeature = .customInvest }
                } label: {
                    HStack {
                        Label("상품 추가", systemImage: "plus.square.on.square")
                        if !purchases.allows(.customInvest) {
                            Spacer()
                            ProLockBadge(feature: .customInvest)
                        }
                    }
                }
            }

            // 우리집 가게 관리
            Section("🏪 우리집 가게") {
                ForEach(storeItems) { item in
                    HStack {
                        Text(item.emoji)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline)
                            Text("\(item.priceWon.comma)원 → \(settings.coinPrice(forWon: item.priceWon).comma) \(settings.currencyName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(isOn: Binding(
                            get: { item.isActive },
                            set: { item.isActive = $0; try? context.save() }
                        )) {
                            Text(item.name)
                        }
                        .labelsHidden()
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        context.delete(storeItems[i])
                    }
                    try? context.save()
                }
            }

            // 정한 요일에 용돈 줄 날을 알린다 — 무료 (→ ComebackReminder.swift)
            Section("🔔 용돈 주는 날") {
                ComebackReminderRows(title: "용돈 주는 날 알림")
            }

            // 은행 설정
            Section("⚙️ 은행 설정") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("환율: 1 \(settings.currencyName) =")
                        TextField("10", text: Binding(
                            get: { String(Int(settings.wonPerCoin)) },
                            set: {
                                let won = Int($0.asciiDigits) ?? 0
                                if won > 0 {
                                    settings.wonPerCoin = Double(won)
                                    try? context.save()
                                }
                            }
                        ))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 60)
                        .accessibilityLabel(Text("환율"))
                        Text("원")
                    }
                    Text("예: 실제 1,000원짜리 물건 = \(settings.coinPrice(forWon: exampleAmount).comma) \(settings.currencyName). 가게 물품의 \(settings.currencyName) 가격이 이 환율로 자동 계산돼요.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("화폐 이름")
                    Spacer()
                    TextField("화폐 이름", text: Binding(
                        get: { settings.currencyName },
                        set: { settings.currencyName = $0; try? context.save() }
                    ))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("주간 저축 이자율: \(settings.weeklyInterestRate.cleanPercent)%")
                    Slider(value: Binding(
                        get: { settings.weeklyInterestRate },
                        set: { settings.weeklyInterestRate = $0; try? context.save() }
                    ), in: 0...20, step: 0.5)
                    .accessibilityLabel(Text("주간 저축 이자율"))
                    .accessibilityValue(Text(verbatim: "\(settings.weeklyInterestRate.cleanPercent)%"))
                }

                if purchases.allows(.inflation) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("주간 물가 상승률: \(settings.weeklyInflationRate.cleanPercent)%")
                        Slider(value: Binding(
                            get: { settings.weeklyInflationRate },
                            set: { settings.weeklyInflationRate = $0; try? context.save() }
                        ), in: 0...10, step: 0.5)
                        .accessibilityLabel(Text("주간 물가 상승률"))
                        .accessibilityValue(Text(verbatim: "\(settings.weeklyInflationRate.cleanPercent)%"))
                        Text("매주 우리집 물가지수가 이만큼 올라요 (현재 지수 \(Int(settings.priceIndex.rounded()))). 0%로 두면 인플레이션이 없어요. 물가에 맞춰 실제 간식·장난감 가격도 조금씩 올려 주면 아이가 돈의 가치 변화를 몸으로 배워요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // 물가 상승 체험은 Pro. 무료에서는 물가가 오르지 않는다(0%).
                    Button {
                        paywallFeature = .inflation
                    } label: {
                        HStack {
                            Text("주간 물가 상승률")
                                .foregroundStyle(.primary)
                            Spacer()
                            ProLockBadge(feature: .inflation)
                        }
                    }
                }

                HStack {
                    Text("PIN 변경")
                    Spacer()
                    SecureField("새 PIN 4자리", text: $newPIN)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                        .onChange(of: newPIN) { _, v in
                            newPIN = String(v.asciiDigits.prefix(4))
                        }
                    Button("저장") {
                        guard newPIN.count == 4 else { return }
                        settings.parentPIN = newPIN
                        newPIN = ""
                        try? context.save()
                    }
                    .disabled(newPIN.count != 4)
                }
            }

            // 지원
            Section {
                LeeoSupportSection<FamilyBankSpec>()
                NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                LeeoShareAppLink<FamilyBankSpec>()
            } header: {
                Text("지원")
            }

            // 초기화
            Section {
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("모든 데이터 초기화", systemImage: "trash.fill")
                }
            } footer: {
                Text("모든 구성원, 거래 기록, 투자 상품이 삭제되고 처음 설정 화면으로 돌아갑니다.")
            }
        }
        .navigationTitle("🏦 부모 모드")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onLock()
                } label: {
                    Label("잠그기", systemImage: "lock.fill")
                }
            }
        }
        .sheet(isPresented: $showAddProduct) {
            AddProductSheet()
        }
        .sheet(item: $paywallFeature) { feature in
            PaywallView(highlight: feature)
        }
        // 할인 기간이면 부모 화면을 연 뒤 한 번 할인 배너를 띄운다 — 아이 화면에는 띄우지 않는다 (LeeoKit).
        .leeoSaleBanner { showPlans = true }
        .sheet(isPresented: $showPlans) {
            PaywallView()
        }
        // 첫 이자 카드에서 들어온 길. 그 순간에 맞는 저축 목표(Pro)를 앞세우고, 통계에 따로 남긴다.
        .sheet(isPresented: $showInterestPlans) {
            PaywallView(highlight: .savingsGoal, reason: "firstInterest")
        }
        .sheet(isPresented: $showLifetimePlans) {
            PaywallView(term: .lifetime)
        }
        .sheet(isPresented: $showGraduation) {
            LeeoGraduationOfferView(graduate: purchases.product(ProEntitlement.graduateID)) {
                await purchases.refresh()
            }
            .onAppear { purchases.markGraduationOffered() }
        }
        .manageSubscriptionsSheet(isPresented: $managingSubscription)
        // 선물이 안 되면 결제 번호 · 코드를 붙여 문의한다.
        // LeeoFeedbackView 는 자기 NavigationStack 과 닫기 단추를 갖고 있다 — 감싸지 않는다.
        .sheet(isPresented: $showGiftSupport) {
            LeeoFeedbackView<FamilyBankSpec>(initialType: .bug, extraInfo: purchases.gifts.flatMap(\.supportLines),
                                             initialCategory: .purchase)
        }
        // 연 구독 6개월째와 갱신 7일 전에 한 번씩, 구독 졸업 평생가를 보인다(부모 모드 안에서만).
        .task {
            await purchases.refresh()
            if purchases.graduationIsDue { showGraduation = true }
        }
        .confirmationDialog("정말 모든 데이터를 삭제할까요?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("전부 삭제", role: .destructive) { resetAll() }
            Button("취소", role: .cancel) {}
        }
    }

    // MARK: 요금제와 응원

    private var planSection: some View {
        Section {
            // 산 사람은 눌러서 내 회원 카드로 들어간다
            LeeoPlanLink<FamilyBankSpec>(purchases.tier.plan) {
                HStack {
                    Text("지금 쓰는 칸")
                    Spacer()
                    Text(purchases.tier.title)
                        .foregroundStyle(.secondary)
                }
            } plans: {
                PaywallView()
            }
            if purchases.tier < .pro {
                Button("요금제 보기") { showPlans = true }
            }
            // 구독하는 분은 졸업가로, 아직 평생이 없는 분은 평생 길로.
            if purchases.product(ProEntitlement.graduateID) != nil && purchases.subscription != nil {
                Button(LeeoLadderText.switchToLifetimeEntry) { showGraduation = true }
            } else if purchases.canBuy(max(purchases.tier, .plus)) {
                Button(LeeoLadderText.switchToLifetimeEntry) { showLifetimePlans = true }
            }
            if purchases.hasSubscription {
                Button("구독 관리") { managingSubscription = true }
            }
            // iCloud 동기화 (Pro). 꺼져 있어도 이 기기의 기록은 그대로다.
            if purchases.allows(.iCloudSync) {
                HStack {
                    Label("iCloud 동기화", systemImage: "icloud.fill")
                    Spacer()
                    Text(CloudSync.isOn ? String(localized: "켜짐") : String(localized: "앱을 다시 열면 켜져요"))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            } else {
                Button {
                    paywallFeature = .iCloudSync
                } label: {
                    HStack {
                        Label("iCloud 동기화", systemImage: "icloud.fill")
                            .foregroundStyle(.primary)
                        Spacer()
                        ProLockBadge(feature: .iCloudSync)
                    }
                }
            }

            // 개발자 응원하기: 판매 중인 팁이 있어야 선다
            if let tipJar = FamilyBankSpec.tipJar {
                LeeoTipJarLink<FamilyBankSpec>(tipJar: tipJar)
            }
            // 선물 보내기 · 받은 코드 넣기: 선물 상품이 와야 선다
            if let gift = purchases.gift, let last = purchases.gifts.last {
                GiftRows(gift: gift, last: last, gifts: purchases.gifts, isPro: purchases.tier == .pro,
                         onContactSupport: { showGiftSupport = true })
            }

            // 구매 복원은 칸 끝에
            Button("구매 복원") { Task { await purchases.restore() } }
                .disabled(purchases.isWorking)
            if let message = purchases.failureMessage {
                Text(message)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(LeeoTipText.planSection)
        } footer: {
            Text("iCloud 동기화는 아이폰과 아이패드의 기록을 맞춰요. 꺼져 있어도 이 기기의 기록은 그대로예요.")
        }
    }

    private func resetAll() {
        try? context.delete(model: MoneyTransaction.self)
        try? context.delete(model: Holding.self)
        try? context.delete(model: InvestProduct.self)
        try? context.delete(model: HouseholdItem.self)
        try? context.delete(model: FamilyMember.self)
        try? context.delete(model: FamilySettings.self)
        try? context.save()
    }
}

// MARK: - 선물

/// 요금제 칸 안, 응원 줄 아래의 **선물** 줄. Plus · Pro 를 다른 사람에게 보내고(보내는 사람은 소모성 선물 상품을 산다),
/// 받은 코드는 여기서 넣는다.
///
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`). 단, 이미 결제했거나 주고받은 선물이 있는 사람에게는 늘 보인다.
/// ⚠️ 문구는 LeeoKit 카탈로그에 있다(`LeeoGiftText`).
/// ⚠️ 엔진(`LeeoGiftStore`)은 따로 관찰한다. 상품은 앱이 뜬 뒤에 오는데 `PurchaseManager` 는 그 변화를 알리지 않는다.
///    첫 선물과 마지막 선물을 지켜본다. 상품은 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
private struct GiftRows: View {
    @ObservedObject var gift: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    let isPro: Bool
    let onContactSupport: () -> Void

    /// 보낼 수 있는 선물, 싼 것부터: Plus 1개월 · 1년, Pro 1개월 · 1년 · 평생.
    private var senders: [LeeoGiftStore] {
        let terms: [LeeoGiftTerm] = [.month, .year, .lifetime]
        func rank(_ gift: LeeoGiftStore) -> Int {
            (gift.config.tierName == "Plus" ? 0 : 10) + (terms.firstIndex(of: gift.config.term) ?? 0)
        }
        return gifts
            .filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
            .sorted { rank($0) < rank($1) }
    }

    var body: some View {
        let senders = self.senders
        if !senders.isEmpty {
            NavigationLink {
                LeeoGiftPickerView<FamilyBankSpec>(gifts: senders, showsRedeemLink: false,
                                                   onContactSupport: onContactSupport)
            } label: {
                Label(LeeoGiftText.sendEntry, systemImage: "gift.fill")
            }
        }
        // 이미 Pro 인 사람은 받을 것이 없다. 받은 적이 있으면 그 기록을 볼 수 있게만 남긴다.
        if (!senders.isEmpty || gift.redeemed != nil) && (!isPro || gift.redeemed != nil) {
            NavigationLink {
                LeeoGiftRedeemView<FamilyBankSpec>(gift: gift, onContactSupport: onContactSupport)
            } label: {
                Label(LeeoGiftText.redeemEntry, systemImage: "giftcard")
            }
        }
    }
}

// MARK: - 용돈 주기 / 차감

struct GiveMoneyView: View {
    let settings: FamilySettings

    @Environment(\.modelContext) private var context
    @Query(sort: \FamilyMember.createdAt) private var members: [FamilyMember]

    @State private var selectedIndex = 0
    @State private var amountText = ""
    @State private var memo = ""
    @State private var mode: Mode = .give
    @State private var showResult = false
    @State private var resultMessage = ""

    enum Mode: String, CaseIterable {
        case give = "용돈 주기"
        case deduct = "차감하기"
    }

    private var children: [FamilyMember] { members.filter { $0.isChild } }
    private var amount: Int { Int(amountText) ?? 0 }
    private var target: FamilyMember? {
        children.indices.contains(selectedIndex) ? children[selectedIndex] : children.first
    }

    private let quickMemos = ["주간 용돈 📅", "심부름 🏃", "숙제 완료 📚", "청소 도움 🧹", "착한 일 💝"]

    var body: some View {
        Form {
            Section("누구에게?") {
                if children.isEmpty {
                    Text("등록된 자녀가 없어요")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("자녀", selection: $selectedIndex) {
                        ForEach(children.indices, id: \.self) { i in
                            Text("\(children[i].emoji) \(children[i].name)").tag(i)
                        }
                    }
                    .pickerStyle(.menu)
                    if let target {
                        HStack {
                            Text("현재 지갑")
                            Spacer()
                            Text("\(target.balance.comma) \(settings.currencyName)")
                                .foregroundStyle(.secondary)
                                .leeoRolling(target.balance)
                        }
                    }
                }
            }

            Section("얼마나?") {
                Picker("종류", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        Text(LocalizedStringKey(m.rawValue)).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                AmountField(placeholder: String(localized: "금액"), text: $amountText)

                HStack {
                    ForEach([500, 1000, 5000], id: \.self) { preset in
                        Button("+\(preset.comma)".ltr) {
                            amountText = "\((Int(amountText) ?? 0) + preset)"
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                }
            }

            Section("이유") {
                TextField("메모 (예: 주간 용돈)", text: $memo)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(quickMemos, id: \.self) { q in
                            Button(q) { memo = q }
                                .buttonStyle(.bordered)
                                .font(.caption)
                        }
                    }
                }
            }

            Section {
                Button {
                    perform()
                } label: {
                    Label(mode == .give ? String(localized: "\(amount.comma) \(settings.currencyName) 주기") : String(localized: "\(amount.comma) \(settings.currencyName) 차감"),
                          systemImage: mode == .give ? "gift.fill" : "minus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .disabled(amount <= 0 || target == nil)
            }
        }
        .navigationTitle("💸 용돈 관리")
        .navigationBarTitleDisplayMode(.inline)
        .alert("알림", isPresented: $showResult) {
            Button("확인") {}
        } message: {
            Text(resultMessage)
        }
    }

    private func perform() {
        guard let target else { return }
        if mode == .give {
            BankEngine.give(to: target, amount: amount, memo: memo, context: context)
            // Siri 가 "용돈 주기" 를 배우게 같은 일을 알린다 (→ AllowanceIntents.swift)
            let intent = GiveAllowanceIntent()
            intent.child = ChildEntity(target)
            intent.amount = amount
            IntentDonationManager.shared.donate(intent: intent)
            resultMessage = String(localized: "\(target.name)에게 \(amount.comma) \(settings.currencyName)을(를) 줬어요! 🎁")
            amountText = ""
        } else {
            let ok = BankEngine.deduct(from: target, amount: amount, memo: memo, context: context)
            resultMessage = ok
                ? String(localized: "\(target.name)의 지갑에서 \(amount.comma) \(settings.currencyName)을(를) 차감했어요.")
                : String(localized: "\(target.name)의 지갑 잔액이 부족해요.")
            if ok { amountText = "" }
        }
        showResult = true
    }
}

// MARK: - 구성원 추가 시트

struct AddMemberSheet: View {
    let settings: FamilySettings

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var members: [FamilyMember]

    @State private var name = ""
    @State private var emoji = "😀"
    @State private var role: MemberRole = .child
    @State private var purchases = PurchaseManager.shared
    @State private var showPaywall = false

    /// 무료로는 자녀 2명까지. 이미 그보다 많은 가족은 그대로 쓰고, 새 자녀만 막는다.
    private var childLimitReached: Bool {
        !purchases.allows(.moreChildren) && members.filter(\.isChild).count >= ProEntitlement.freeChildLimit
    }
    /// 자녀 추가 완료 후 초대장을 보여줄 대상
    @State private var invitee: FamilyMember?

    private let emojis = ["😀", "😎", "🦖", "🐱", "🐶", "🦄", "👑", "🌟", "⚽️", "🎀", "👨", "👩"]

    var body: some View {
        NavigationStack {
            if let invitee {
                InviteCardView(member: invitee, settings: settings)
                    .navigationTitle("💌 초대장")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("완료", systemImage: "checkmark") { dismiss() }
                        }
                    }
            } else {
                addForm
            }
        }
    }

    private var addForm: some View {
        Form {
            Section {
                TextField("이름", text: $name)
            }
            Section("이모지") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(emojis, id: \.self) { e in
                            Button {
                                emoji = e
                            } label: {
                                Text(e)
                                    .font(.title2)
                                    .padding(6)
                                    .background(emoji == e ? Color.accentColor.opacity(0.2) : Color.clear)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(emoji == e ? .isSelected : [])
                        }
                    }
                }
            }
            Section {
                Picker("역할", selection: $role) {
                    ForEach(MemberRole.allCases) { r in
                        Text(LocalizedStringKey(r.rawValue)).tag(r)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("역할")
            } footer: {
                if role == .child && childLimitReached {
                    Text("무료로는 자녀 \(ProEntitlement.freeChildLimit)명까지예요. Plus에서는 몇 명이든 함께해요.")
                }
            }
        }
        .navigationTitle("구성원 추가")
        .sheet(isPresented: $showPaywall) {
            PaywallView(highlight: .moreChildren)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("취소", systemImage: "xmark") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("추가", systemImage: "plus") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { return }
                    if role == .child && childLimitReached {
                        showPaywall = true
                        return
                    }
                    let member = FamilyMember(name: trimmed, emoji: emoji, role: role)
                    context.insert(member)
                    try? context.save()
                    if member.isChild {
                        invitee = member  // 자녀면 바로 초대장으로
                    } else {
                        dismiss()
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

// MARK: - 가게 물품 추가 시트

struct AddStoreItemSheet: View {
    let settings: FamilySettings

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var emoji = "🛒"
    @State private var priceText = "1000"

    private let emojis = ["🛒", "🥤", "🍪", "🍦", "🍕", "🧸", "🎮", "📺", "📚", "🎬", "🍿", "⚽️"]
    private var priceWon: Int { Int(priceText) ?? 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section("물품 정보") {
                    TextField("물품 이름 (예: 콜라, 게임 30분)", text: $name)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(emojis, id: \.self) { e in
                                Button {
                                    emoji = e
                                } label: {
                                    Text(e)
                                        .font(.title2)
                                        .padding(6)
                                        .background(emoji == e ? Color.accentColor.opacity(0.2) : Color.clear)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(emoji == e ? .isSelected : [])
                            }
                        }
                    }
                }
                Section("실제 가격 (원)") {
                    AmountField(placeholder: String(localized: "실제 세상 가격"), text: $priceText)
                    if priceWon > 0 {
                        HStack {
                            Text("우리집 가격")
                            Spacer()
                            Text("\(settings.coinPrice(forWon: priceWon).comma) \(settings.currencyName)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.tint)
                        }
                        Text("환율 1 \(settings.currencyName) = \(Int(settings.wonPerCoin).comma)원 기준으로 자동 계산돼요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("물품 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("추가", systemImage: "plus") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        guard !trimmed.isEmpty, priceWon > 0 else { return }
                        context.insert(HouseholdItem(name: trimmed, emoji: emoji, priceWon: priceWon))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || priceWon <= 0)
                }
            }
        }
    }
}

// MARK: - 투자 상품 추가 시트

struct AddProductSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var emoji = "📈"
    @State private var detail = ""
    @State private var priceText = "1000"
    @State private var riskLevel: RiskLevel = .medium

    enum RiskLevel: String, CaseIterable {
        case low = "안정형 🐢"
        case medium = "보통형 🐰"
        case high = "위험형 🚀"

        var volatility: Double {
            switch self {
            case .low: return 0.02
            case .medium: return 0.06
            case .high: return 0.15
            }
        }
        var trend: Double {
            switch self {
            case .low: return 0.10
            case .medium: return 0.15
            case .high: return 0.20
            }
        }
    }

    private let emojis = ["📈", "🐢", "🐰", "🚀", "🌳", "⭐️", "🏠", "🍎", "🤖", "🎮"]

    var body: some View {
        NavigationStack {
            Form {
                Section("상품 정보") {
                    TextField("상품 이름 (예: 별빛 펀드)", text: $name)
                    TextField("설명 (선택)", text: $detail)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(emojis, id: \.self) { e in
                                Button {
                                    emoji = e
                                } label: {
                                    Text(e)
                                        .font(.title2)
                                        .padding(6)
                                        .background(emoji == e ? Color.accentColor.opacity(0.2) : Color.clear)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(emoji == e ? .isSelected : [])
                            }
                        }
                    }
                }
                Section("시작 가격") {
                    AmountField(placeholder: String(localized: "1주 가격"), text: $priceText)
                }
                Section("위험도") {
                    Picker("위험도", selection: $riskLevel) {
                        ForEach(RiskLevel.allCases, id: \.self) { r in
                            Text(LocalizedStringKey(r.rawValue)).tag(r)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(riskDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("투자 상품 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("추가", systemImage: "plus") {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        let price = max(10, Int(priceText) ?? 1000)
                        guard !trimmed.isEmpty else { return }
                        let product = InvestProduct(
                            name: trimmed,
                            emoji: emoji,
                            detail: detail.isEmpty ? String(localized: "우리집 투자 상품이에요.") : detail,
                            price: price,
                            volatility: riskLevel.volatility,
                            trend: riskLevel.trend
                        )
                        context.insert(product)
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var riskDescription: String {
        switch riskLevel {
        case .low: return String(localized: "하루 ±2% 정도로 조금씩 움직여요. 잃을 걱정이 적어요.")
        case .medium: return String(localized: "하루 ±6% 정도로 오르내려요. 적당한 도전이에요.")
        case .high: return String(localized: "하루 ±15%까지 크게 움직여요! 크게 벌 수도, 잃을 수도 있어요.")
        }
    }
}
