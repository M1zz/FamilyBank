//
//  AllowanceIntents.swift
//  FamilyBank
//
//  "쑥쑥용돈, 민수한테 용돈 줘" — 앱을 열지 않고 아이 지갑에 넣는다(부모 = 중앙은행).
//  "쑥쑥용돈, 민수 잔액" — 지갑과 저금을 알려 준다.
//  앱의 "용돈 주기"와 같은 길(BankEngine.give)을 탄다.
//
//  돈 이야기라 둘 다 기기 잠금을 풀어야 돈다. 이 기기가 자녀 폰 모드면 용돈 주기는 막고(부모 PIN 우회 금지),
//  잔액은 그 아이 것만 알려 준다. 결과는 숫자(지갑 잔액)로도 돌려줘 단축어에서 이어 쓸 수 있다.
//

import AppIntents
import CoreSpotlight
import CoreTransferable
import Foundation
import SwiftData

struct ChildEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("아이", comment: "Siri: a child in the family bank")
    )
    static let defaultQuery = ChildQuery()

    let id: String
    let name: String
    let emoji: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(emoji) \(name)") }

    init(_ member: FamilyMember) {
        id = member.uid
        name = member.name
        emoji = member.emoji
    }
}

/// 아이 이름을 Spotlight 에 실어, Siri 가 "민수" 를 이 앱의 아이로 알아보게 한다.
@available(iOS 18.0, *)
extension ChildEntity: IndexedEntity {}

extension ChildEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.name)
    }
}

/// 이 기기가 자녀 폰 모드일 때 그 아이의 uid (→ KidModeStorage). 아니면 nil.
private var kidModeUID: String? {
    let uid = UserDefaults.standard.string(forKey: KidModeStorage.key) ?? ""
    return uid.isEmpty ? nil : uid
}

struct ChildQuery: EntityStringQuery {
    @Dependency private var container: ModelContainer

    func entities(for identifiers: [String]) async throws -> [ChildEntity] {
        FamilyBankLibrary.children(in: container).filter { identifiers.contains($0.uid) }.map(ChildEntity.init)
    }

    func entities(matching string: String) async throws -> [ChildEntity] {
        FamilyBankLibrary.children(in: container).filter { $0.name.localizedCaseInsensitiveContains(string) }.map(ChildEntity.init)
    }

    func suggestedEntities() async throws -> [ChildEntity] {
        FamilyBankLibrary.children(in: container).map(ChildEntity.init)
    }
}

struct GiveAllowanceIntent: AppIntent {
    static let title = LocalizedStringResource("용돈 주기", comment: "Siri: give allowance to a child")
    static let description = IntentDescription(
        LocalizedStringResource("아이 지갑에 용돈을 넣습니다.", comment: "Siri: give allowance description")
    )

    @Parameter(title: LocalizedStringResource("아이", comment: "Siri: child parameter"),
               description: LocalizedStringResource("용돈을 받을 아이", comment: "Siri: description of the child who receives allowance"),
               requestValueDialog: IntentDialog(LocalizedStringResource("누구에게 줄까요?", comment: "Siri: ask which child")))
    var child: ChildEntity

    @Parameter(title: LocalizedStringResource("금액", comment: "Siri: amount parameter"),
               description: LocalizedStringResource("아이 지갑에 넣을 금액", comment: "Siri: description of the allowance amount"),
               inclusiveRange: (1, 10_000_000),
               requestValueDialog: IntentDialog(LocalizedStringResource("얼마를 줄까요?", comment: "Siri: ask amount")))
    var amount: Int

    @Parameter(title: LocalizedStringResource("메모", comment: "Siri: optional memo for the allowance"),
               description: LocalizedStringResource("장부에 남길 메모", comment: "Siri: description of the allowance memo"))
    var memo: String?

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$child)에게 \(\.$amount) 주기") {
            \.$memo
        }
    }

    @Dependency private var container: ModelContainer

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        // 자녀 폰에서는 부모 모드(PIN) 밖이므로 용돈을 넣을 수 없다.
        guard kidModeUID == nil else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("자녀 폰 모드에서는 용돈을 줄 수 없어요. 부모님 기기에서 해 주세요.", comment: "Siri: giving allowance is blocked in kid phone mode")))
        }
        let context = ModelContext(container)
        guard let member = FamilyBankLibrary.children(in: container, context: context).first(where: { $0.uid == child.id }) else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("그 아이를 찾지 못했어요.", comment: "Siri: child not found")))
        }
        BankEngine.give(to: member, amount: amount,
                        memo: (memo ?? "").trimmingCharacters(in: .whitespacesAndNewlines), context: context)
        let money = FamilyBankLibrary.money(in: context)
        return .result(value: member.balance, dialog: IntentDialog(LocalizedStringResource("\(member.name)에게 \(money(amount))을 줬어요. 지갑에 \(money(member.balance)) 있어요.", comment: "Siri: allowance given. Arguments: child, amount, new balance")))
    }
}

struct ChildBalanceIntent: AppIntent {
    static let title = LocalizedStringResource("잔액 보기", comment: "Siri: a child's balance")
    static let description = IntentDescription(
        LocalizedStringResource("아이의 지갑과 저금을 알려 줍니다.", comment: "Siri: balance description")
    )

    @Parameter(title: LocalizedStringResource("아이", comment: "Siri: child parameter"),
               description: LocalizedStringResource("잔액을 알아볼 아이", comment: "Siri: description of the child whose balance to check"),
               requestValueDialog: IntentDialog(LocalizedStringResource("누구의 잔액인가요?", comment: "Siri: ask whose balance")))
    var child: ChildEntity

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$child)의 잔액")
    }

    @Dependency private var container: ModelContainer

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        // 자녀 폰에서는 그 아이 화면만 보이듯, 잔액도 그 아이 것만.
        if let own = kidModeUID, own != child.id {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("자녀 폰 모드에서는 내 잔액만 볼 수 있어요.", comment: "Siri: in kid phone mode only the kid's own balance is available")))
        }
        let context = ModelContext(container)
        guard let member = FamilyBankLibrary.children(in: container, context: context).first(where: { $0.uid == child.id }) else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("그 아이를 찾지 못했어요.", comment: "Siri: child not found")))
        }
        let money = FamilyBankLibrary.money(in: context)
        return .result(value: member.balance, dialog: IntentDialog(LocalizedStringResource("\(member.name) 지갑에 \(money(member.balance)), 저금 \(money(member.savings)) 있어요.", comment: "Siri: balance. Arguments: child, wallet, savings")))
    }
}

struct FamilyBankShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GiveAllowanceIntent(),
            phrases: ["Hand out allowance in \(.applicationName)", "Give \(\.$child) allowance in \(.applicationName)", "Give allowance in \(.applicationName)"],
            shortTitle: "Give Allowance",
            systemImageName: "wonsign.circle"
        )
        AppShortcut(
            intent: ChildBalanceIntent(),
            phrases: ["What’s the balance in \(.applicationName)", "\(\.$child) balance in \(.applicationName)", "Check balance in \(.applicationName)"],
            shortTitle: "Check Balance",
            systemImageName: "banknote"
        )
    }
}

enum FamilyBankLibrary {
    static func children(in container: ModelContainer, context: ModelContext? = nil) -> [FamilyMember] {
        let context = context ?? ModelContext(container)
        return ((try? context.fetch(FetchDescriptor<FamilyMember>())) ?? []).filter(\.isChild)
    }

    /// 홈 화면 위젯에 아이들 잔액을 넘긴다 (→ WidgetRow.swift). 자녀 폰이면 그 아이 것만.
    @MainActor static func refreshWidget(_ container: ModelContainer) {
        let context = container.mainContext
        let kid = UserDefaults.standard.string(forKey: KidModeStorage.key) ?? ""
        let children = children(in: container, context: context)
            .filter { kid.isEmpty || $0.uid == kid }
            .sorted { $0.createdAt < $1.createdAt }
        let settings = try? context.fetch(FetchDescriptor<FamilySettings>(sortBy: [SortDescriptor(\.createdAt)])).first
        WidgetRow.save(widgetRows(children, settings: settings))
    }

    static func widgetRows(_ children: [FamilyMember], settings: FamilySettings?) -> [WidgetRow] {
        children.prefix(3).map { child in
            let interest = Int((Double(child.savings) * (settings?.weeklyInterestRate ?? 0) / 100).rounded())
            let payday = child.lastInterestDate.addingTimeInterval(7 * 24 * 60 * 60)
                .formatted(Date.FormatStyle(locale: AppLocale.current, calendar: AppLocale.current.calendar).month(.abbreviated).day())
            return WidgetRow(id: child.uid, title: "\(child.emoji) \(child.name)",
                             // 저축이 없으면 붙을 이자도 없다.
                             detail: interest > 0 ? "\(String(localized: "이자")) \("+\(interest.comma)".ltr) · \(payday)" : "",
                             value: "\(child.balance.comma) \(settings?.currencyName ?? "")")
        }
    }

    /// Spotlight 에 싣는 아이 목록을 지금 것에 맞춘다. 앱을 열 때와 뒤로 보낼 때 부른다.
    static func reindex(_ container: ModelContainer) async {
        guard #available(iOS 18.0, *) else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: ChildEntity.self)
        try? await index.indexAppEntities(children(in: container).map(ChildEntity.init))
    }

    /// 앱과 같은 표기: "1,000 쑥" 처럼 가족 화폐 이름을 붙인다.
    static func money(in context: ModelContext) -> (Int) -> String {
        let name = (try? context.fetch(FetchDescriptor<FamilySettings>()).first)?.currencyName ?? ""
        return { amount in name.isEmpty ? amount.comma : "\(amount.comma) \(name)" }
    }
}
