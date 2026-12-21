//
//  PurchaseManager.swift
//  쑥쑥용돈
//
//  Plus · Pro 를 파는 자리. **속은 전부 `LeeoStore` 다.**
//  상품 로드 · 구매 · 복원 · 거래 리스너(다른 기기, 가족 공유, 구입 요청 승인, 환불, 만료)는 LeeoStore 안에 있다.
//  여기는 그 값을 SwiftUI `@Observable` 로 옮기고 앱의 칸(`ProEntitlement`)으로 바꿀 뿐이다.
//

import Foundation
import Combine
import StoreKit
import SwiftUI
import LeeoKit

@MainActor
@Observable
final class PurchaseManager {

    static let shared = PurchaseManager()

    @ObservationIgnored let store: LeeoStore

    /// 지금 쓰는 칸. 화면은 이 값(과 `allows`)만 본다.
    private(set) var tier: ProTier = ProEntitlement.tier
    /// 팔기 시작했는가. 아니면 아무것도 막지 않는다 (→ ProEntitlement.isSelling).
    private(set) var isSelling = ProEntitlement.isSelling
    /// 페이월에 설 상품들. 스토어에 아직 없는 상품은 여기 없다.
    private(set) var products: [Product] = []
    /// 이 Apple 계정이 가진 권한 상품들.
    private(set) var ownedProductIDs: Set<String> = []
    /// 지금 살아 있는 구독.
    private(set) var subscription: LeeoGraduation.Subscription?
    /// 페이월 전부터 쓰던 가족이라 Pro 평생인가.
    private(set) var isGrandfathered = false
    private(set) var isWorking = false
    private(set) var failureMessage: String?

    /// 이번 실행에서 영수증을 실제로 읽었는가. 읽기 전에는 캐시에 '무료'를 적지 않는다.
    @ObservationIgnored private var entitlementsChecked = false
    @ObservationIgnored private var observation: AnyCancellable?

    private init() {
        guard let config = FamilyBankSpec.paywall else {
            preconditionFailure("계약에 페이월이 없다. FamilyBankSpec.monetization 을 확인할 것")
        }
        store = LeeoStore(config: config, grandfather: { await Self.isGrandfathered() })
        // objectWillChange 는 값이 바뀌기 직전에 온다. 다음 차례로 미뤄 읽는다.
        observation = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.pull() }
        }
    }

    /// Pro 선물하기 엔진. 화면은 이 엔진을 따로 관찰한다(`ParentModeView` 의 `GiftRows`).
    var gift: LeeoGiftStore? { store.gift }
    /// 선물 엔진 전부(평생 Pro + 구독 선물), Spec 에 적은 순서.
    var gifts: [LeeoGiftStore] { store.gifts }

    func allows(_ feature: ProFeature) -> Bool { !isSelling || tier >= feature.tier }

    func ownsLifetime(_ tier: ProTier) -> Bool { ProEntitlement.ownsLifetime(tier, in: ownedProductIDs) }

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    func owns(_ productID: String) -> Bool { ownedProductIDs.contains(productID) }

    /// 지금 살아 있는 자동 갱신 구독이 있는가(주 · 월 · 연). 있으면 설정에 '구독 관리'가 선다.
    var hasSubscription: Bool { !ownedProductIDs.isDisjoint(with: ProEntitlement.subscriptionIDs) }

    /// 이 칸을 아직 살 것이 있는가. 평생으로 이미 가졌으면 없다. 구독으로 쓰는 칸은 평생으로 바꿀 수 있다.
    func canBuy(_ tier: ProTier) -> Bool {
        if isGrandfathered || ownsLifetime(.pro) { return false }
        if tier == .plus && ownsLifetime(.plus) { return false }
        return self.tier <= tier
    }

    // MARK: - 상태 맞추기

    /// 영수증을 다시 읽어 칸을 정한다. 앱이 켜질 때와 돌아올 때마다 부른다.
    func refresh() async {
        await store.refreshEntitlements()
        await store.loadProducts()
        entitlementsChecked = true
        subscription = await Self.yearlySubscription()
        pull()
    }

    func loadProducts() async {
        await store.loadProducts()
        pull()
    }

    /// 구독 졸업을 제안할 때인가. 6개월째와 갱신 7일 전에 한 번씩.
    var graduationIsDue: Bool {
        guard let subscription, product(ProEntitlement.graduateID) != nil else { return false }
        return LeeoGraduation.isDue(subscription, lastOffered: LeeoGraduation.lastOffered())
    }

    func markGraduationOffered() { LeeoGraduation.markOffered() }

    // MARK: - 사기 / 되찾기

    /// ⚠️ `action` 은 페이월의 `@Environment(\.purchase)` 다. 아이패드에서 결제 시트가 엉뚱한 창에 뜨지 않게.
    func purchase(_ product: Product, using action: PurchaseAction) async {
        _ = await store.purchase(product) { try await action($0) }
        entitlementsChecked = true
        subscription = await Self.yearlySubscription()
        pull()
    }

    func restore() async {
        await store.restore()
        entitlementsChecked = true
        subscription = await Self.yearlySubscription()
        pull()
        if tier == .free, failureMessage == nil {
            failureMessage = String(localized: "이 Apple 계정에서 구매한 기록을 찾지 못했어요.")
        }
    }

    // MARK: -

    private func pull() {
        if entitlementsChecked {
            ProEntitlement.setTier(store.isGrandfathered ? .pro : ProEntitlement.tier(owning: store.purchasedProductIDs))
        }
        tier = ProEntitlement.tier
        isGrandfathered = store.isGrandfathered
        products = store.products
        ownedProductIDs = store.purchasedProductIDs
        isWorking = store.purchasingProductID != nil || store.isRestoring
        failureMessage = store.lastError
        if !isSelling, products.contains(where: { ProEntitlement.tierByProduct[$0.id] != nil }) {
            ProEntitlement.markSelling()
            isSelling = true
        }
    }

    /// 연 구독 중이면 그 구독. 졸업가는 연 구독에만 준다(주 · 월 구독에 주면 한 주 값으로 평생이 싸진다).
    private static func yearlySubscription() async -> LeeoGraduation.Subscription? {
        await LeeoGraduation.currentSubscription(among: ProEntitlement.yearlyIDs)
    }

    /// 페이월 전부터 쓰던 사람은 Pro 평생이다.
    ///  ① 이 기기에 페이월 전부터 우리집 은행이 있었다 (`ProEntitlement.noteFamilyBeforePaywall`).
    ///  ② 이 Apple 계정이 무료 시절 빌드(`lastFreeBuild` 이하)로 앱을 처음 받았다.
    /// ⚠️ 샌드박스 · TestFlight 의 `originalAppVersion` 은 늘 "1.0" 이라 출시 환경에서만 ②를 본다.
    /// ⚠️ 샌드박스(심사 · TestFlight)와 Xcode 실행에서는 ①도 세지 않는다. 옛 빌드 위에 새 빌드를 깐 심사 기기가
    ///    Pro 평생이 되면 구매 단추가 하나도 서지 않아, 심사자가 인앱 결제를 찾지 못한다(2.1(b) 리젝).
    ///    환경을 확인하지 못한 날(영수증을 못 읽음)은 쓰던 가족 편을 든다.
    private static func isGrandfathered() async -> Bool {
        var app: AppTransaction?
        if let result = try? await AppTransaction.shared, case .verified(let verified) = result { app = verified }
        if let app, app.environment != .production { return false }
        if ProEntitlement.hadFamilyBeforePaywall { return true }
        guard let app, let build = Int(app.originalAppVersion) else { return false }
        return build <= ProEntitlement.lastFreeBuild
    }
}
