//
//  HomeView.swift
//  쑥쑥용돈
//
//  가족 구성원별 자산 현황
//

import SwiftUI
import LeeoKit
import SwiftData

struct HomeView: View {
    let settings: FamilySettings
    @Query(sort: \FamilyMember.createdAt) private var members: [FamilyMember]

    private var children: [FamilyMember] { members.filter { $0.isChild } }
    private var parents: [FamilyMember] { members.filter { !$0.isChild } }
    @State private var demoOpensChild = ScreenshotDemo.opensChild
    /// 다가가기: 누른 카드가 그대로 그 사람의 화면이 된다.
    @Namespace private var camera

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !children.isEmpty {
                        sectionHeader(String(localized: "자녀 👧"))
                        ForEach(children) { member in
                            NavigationLink {
                                MemberDetailView(member: member, settings: settings)
                                    .leeoPushIn(id: member.persistentModelID, in: camera)
                            } label: {
                                MemberCard(member: member, settings: settings)
                                    .leeoPushInSource(id: member.persistentModelID, in: camera)
                            }
                            .buttonStyle(.plain)
                            .accessibilityInputLabels([member.name])
                        }
                    }

                    if !parents.isEmpty {
                        sectionHeader(String(localized: "부모 🏦"))
                        ForEach(parents) { member in
                            NavigationLink {
                                MemberDetailView(member: member, settings: settings)
                                    .leeoPushIn(id: member.persistentModelID, in: camera)
                            } label: {
                                MemberCard(member: member, settings: settings)
                                    .leeoPushInSource(id: member.persistentModelID, in: camera)
                            }
                            .buttonStyle(.plain)
                            .accessibilityInputLabels([member.name])
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $demoOpensChild) {
                if let child = children.first {
                    MemberDetailView(member: child, settings: settings)
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - 구성원 카드

struct MemberCard: View {
    let member: FamilyMember
    let settings: FamilySettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveStack(alignment: .leading) {
                Text(member.emoji)
                    .font(.system(size: 36))
                    .accessibilityHidden(true)
                Text(member.name)
                    .font(.headline)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("총자산")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    MoneyText(amount: member.totalAssets, currencyName: settings.currencyName, font: .title3)
                }
            }

            AdaptiveStack(spacing: 8) {
                assetChip(String(localized: "지갑"), member.balance, Color("Leaf"))
                assetChip(String(localized: "저축"), member.savings, Color("Piggy"))
                assetChip(String(localized: "투자"), member.investValue, Color("Grape"))
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func assetChip(_ label: String, _ amount: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.body)
                .foregroundStyle(.secondary)
            Text(amount.comma)
                .font(.body.weight(.bold))
                .leeoRolling(amount)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
