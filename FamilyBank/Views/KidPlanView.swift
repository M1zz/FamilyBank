//
//  KidPlanView.swift
//  쑥쑥용돈
//
//  아이마다 정하는 두 가지: 매주 저절로 들어가는 용돈과 저축 목표
//

import SwiftUI
import LeeoKit
import SwiftData

/// 부모 모드의 아이 한 줄. 자동 용돈이 켜져 있으면 요일과 금액을 보인다.
struct KidPlanRow: View {
    let member: FamilyMember

    var body: some View {
        HStack {
            Text(member.emoji)
                .accessibilityHidden(true)
            Text(member.name)
            Spacer()
            if member.autoAllowance > 0 {
                Text(verbatim: "\(Calendar.current.shortWeekdaySymbols[member.autoAllowanceWeekday - 1]) · \(member.autoAllowance.comma)")
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct KidPlanView: View {
    @Bindable var member: FamilyMember
    let settings: FamilySettings

    @Environment(\.modelContext) private var context

    var body: some View {
        Form {
            Section {
                AmountField(placeholder: String(localized: "매주 넣을 금액"), text: amount)
                Picker("요일", selection: weekday) {
                    let calendar = Calendar.current
                    ForEach((0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }, id: \.self) { day in
                        Text(calendar.weekdaySymbols[day - 1]).tag(day)
                    }
                }
                if let next = member.nextAutoAllowance {
                    LabeledContent("다음 용돈", value: next.formatted(.dateTime.month().day().weekday().locale(AppLocale.current)))
                }
            } header: {
                Text("용돈 자동 지급")
            } footer: {
                Text("부모 기기에서 앱을 열면 지난 용돈이 한꺼번에 들어가요. 금액을 비우면 꺼져요.")
                    .font(.body)
            }

            Section("저축 목표") {
                GoalRows(member: member, settings: settings, canEdit: true)
            }
        }
        .navigationTitle(member.name)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { try? context.save() }
    }

    private var amount: Binding<String> {
        Binding {
            member.autoAllowance > 0 ? String(member.autoAllowance) : ""
        } set: {
            BankEngine.setAutoAllowance(for: member, amount: Int($0.asciiDigits) ?? 0, weekday: member.autoAllowanceWeekday)
        }
    }

    private var weekday: Binding<Int> {
        Binding {
            member.autoAllowanceWeekday
        } set: {
            BankEngine.setAutoAllowance(for: member, amount: member.autoAllowance, weekday: $0)
        }
    }
}

/// 저축 목표: 이름 · 금액 · 모은 만큼. 부모 모드와 저축통장이 함께 쓴다.
struct GoalRows: View {
    @Bindable var member: FamilyMember
    let settings: FamilySettings
    let canEdit: Bool

    var body: some View {
        if canEdit {
            TextField("갖고 싶은 것", text: $member.goalName)
            AmountField(placeholder: String(localized: "목표 금액"), text: Binding(
                get: { member.goalAmount > 0 ? String(member.goalAmount) : "" },
                set: { member.goalAmount = Int($0.asciiDigits) ?? 0 }
            ))
        } else {
            LabeledContent(member.goalName, value: member.goalAmount.comma)
        }
        if let progress = member.goalProgress {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: progress)
                    .tint(Color("Piggy"))
                    // 슬로 모션: 목표에 닿는 마지막 한 칸만 느리게 찬다.
                    .animation(progress >= 1 ? .leeoSlowFinish : .default, value: progress)
                    .accessibilityHidden(true)
                Text(progress >= 1
                     ? String(localized: "목표를 다 모았어요! 🎉")
                     : String(localized: "\((member.goalAmount - member.savings).comma) \(settings.currencyName) 더 모으면 돼요"))
                    .fontWeight(.semibold)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
