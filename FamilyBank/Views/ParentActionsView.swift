//
//  ParentActionsView.swift
//  쑥쑥용돈
//
//  액션 탭: PIN 잠금 뒤에서 부모가 자주 하는 일을 큰 버튼으로 빠르게
//

import SwiftUI
import LeeoKit
import SwiftData
import LocalAuthentication

struct ParentActionsView: View {
    @Bindable var settings: FamilySettings
    @State private var unlocked = ScreenshotDemo.startsUnlocked
    @State private var didAutoPrompt = false

    /// 기기에서 Face ID/Touch ID를 쓸 수 있는지와 그 종류.
    /// LAContext 는 물을 때마다 시스템과 동기로 왕복한다. 화면을 그릴 때마다 물으면 메인이 막힐 수 있어
    /// (세끼 1.2.2 가 같은 자리에서 워치독에 죽었다) 앱이 켜진 동안 한 번만 묻는다.
    private static let biometry: (available: Bool, type: LABiometryType) = {
        let context = LAContext()
        let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return (available, context.biometryType)
    }()

    private var biometryAvailable: Bool { Self.biometry.available }

    private var biometryLabel: String {
        Self.biometry.type == .touchID ? String(localized: "Touch ID로 열기") : String(localized: "Face ID로 열기")
    }

    var body: some View {
        NavigationStack {
            if unlocked {
                ActionGridView(settings: settings, onLock: { unlocked = false; didAutoPrompt = false })
            } else {
                VStack(spacing: 16) {
                    PINEntryView(title: String(localized: "부모 확인이 필요해요"), correctPIN: settings.parentPIN) {
                        unlocked = true
                    }
                    if biometryAvailable {
                        Button {
                            authenticateWithBiometrics()
                        } label: {
                            Label(biometryLabel, systemImage: "faceid")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .navigationTitle("⚡️ 액션")
                .navigationBarTitleDisplayMode(.inline)
                .onAppear {
                    // 잠금 화면이 뜨면 한 번 자동으로 Face ID 시도
                    guard !didAutoPrompt else { return }
                    didAutoPrompt = true
                    authenticateWithBiometrics()
                }
            }
        }
    }

    /// 기기 암호가 아닌 생체 인증만 사용 — 실패하면 앱의 부모 PIN으로 폴백
    private func authenticateWithBiometrics() {
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "PIN 입력")
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                               localizedReason: String(localized: "부모 확인을 위해 사용해요")) { success, _ in
            if success {
                DispatchQueue.main.async { unlocked = true }
            }
        }
    }
}

// MARK: - 액션 버튼 그리드

struct ActionGridView: View {
    @Bindable var settings: FamilySettings
    let onLock: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \FamilyMember.createdAt) private var members: [FamilyMember]
    @Query(sort: \HouseholdItem.createdAt) private var storeItems: [HouseholdItem]

    @State private var showBarcodeList = false
    @State private var showAddItem = false
    @State private var showAddMember = false
    @State private var showInvitePicker = false
    @State private var showKidModePicker = false
    @State private var inviteTarget: FamilyMember?
    @State private var kidModeCandidate: FamilyMember?
    @AppStorage(KidModeStorage.key) private var kidModeUID = ""
    @State private var purchases = PurchaseManager.shared
    @State private var paywallFeature: ProFeature?

    private var children: [FamilyMember] { members.filter { $0.isChild } }

    /// 무료로는 가게 물품 10개까지. 새로 만드는 것만 본다.
    private var canAddItem: Bool {
        purchases.allows(.moreItems) || storeItems.count < ProEntitlement.freeItemLimit
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            LazyVGrid(columns: typeSize.gridColumns, spacing: 12) {
                NavigationLink {
                    GiveMoneyView(settings: settings)
                } label: {
                    actionCard("💸", String(localized: "용돈 주기"), String(localized: "지급 · 차감"), .pink)
                }
                .buttonStyle(.plain)

                Button {
                    // 바코드 결제는 Pro. 오래 쓸 가족에게 맞는 평생을 먼저 고른다.
                    if purchases.allows(.barcodePay) { showBarcodeList = true } else { paywallFeature = .barcodePay }
                } label: {
                    actionCard("🏷️", String(localized: "물품 바코드"), String(localized: "찍으면 바로 결제"), .orange,
                               locked: purchases.allows(.barcodePay) ? nil : .barcodePay)
                }
                .buttonStyle(.plain)

                Button {
                    if canAddItem { showAddItem = true } else { paywallFeature = .moreItems }
                } label: {
                    actionCard("🏪", String(localized: "물품 추가"), String(localized: "가게에 등록"), .green,
                               locked: canAddItem ? nil : .moreItems)
                }
                .buttonStyle(.plain)

                Button {
                    showInvitePicker = true
                } label: {
                    actionCard("💌", String(localized: "자녀 초대"), String(localized: "초대장 · QR"), .blue)
                }
                .buttonStyle(.plain)

                Button {
                    showKidModePicker = true
                } label: {
                    actionCard("📱", String(localized: "자녀 폰 모드"), String(localized: "이 기기 건네주기"), .purple)
                }
                .buttonStyle(.plain)

                Button {
                    showAddMember = true
                } label: {
                    actionCard("👨‍👩‍👧‍👦", String(localized: "구성원 추가"), String(localized: "가족 등록"), .teal)
                }
                .buttonStyle(.plain)

                NavigationLink {
                    ParentDashboardView(settings: settings, onLock: onLock)
                } label: {
                    actionCard("⚙️", String(localized: "은행 설정"), String(localized: "이자 · 환율 · 물가"), .gray)
                }
                .buttonStyle(.plain)
            }
            .padding()
        }
        // 피사계 심도: 시트가 뜬 동안 액션 격자가 뒤로 물러난다(선택 창에는 걸지 않는다).
        .leeoDepth(paywallFeature != nil || showBarcodeList || showAddItem || showAddMember || inviteTarget != nil)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("⚡️ 액션")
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
        .sheet(item: $paywallFeature) { feature in
            PaywallView(highlight: feature, term: feature == .barcodePay ? .lifetime : .yearly)
        }
        .sheet(isPresented: $showBarcodeList) {
            ItemBarcodeListSheet(settings: settings)
        }
        .sheet(isPresented: $showAddItem) {
            AddStoreItemSheet(settings: settings)
        }
        .sheet(isPresented: $showAddMember) {
            AddMemberSheet(settings: settings)
        }
        .sheet(item: $inviteTarget) { member in
            InviteSheet(member: member, settings: settings)
        }
        .confirmationDialog("누구를 초대할까요?", isPresented: $showInvitePicker, titleVisibility: .visible) {
            ForEach(children) { child in
                Button("\(child.emoji) \(child.name)") { inviteTarget = child }
            }
            Button("취소", role: .cancel) {}
        }
        .confirmationDialog("이 기기를 누구의 폰으로 만들까요? 되돌리려면 부모 PIN이 필요해요.",
                            isPresented: $showKidModePicker, titleVisibility: .visible) {
            ForEach(children) { child in
                Button("\(child.emoji) \(child.name)") { activateKidMode(child) }
            }
            Button("취소", role: .cancel) {}
        }
    }

    private func activateKidMode(_ child: FamilyMember) {
        if child.uid.isEmpty {
            child.uid = UUID().uuidString
            try? context.save()
        }
        kidModeUID = child.uid
    }

    private func actionCard(_ emoji: String, _ title: String, _ subtitle: String, _ color: Color,
                            locked: ProFeature? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(emoji)
                    .font(.system(size: 34))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                if let locked { ProLockBadge(feature: locked) }
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        // 음성 명령은 보이는 제목만 말해도 누를 수 있게
        .accessibilityInputLabels([title])
    }
}
