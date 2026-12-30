//
//  AllowanceWidget.swift
//
//  홈 · 잠금 화면: 아이마다 지갑 잔액과 다음 이자. 무료. 앱이 앱 그룹에 적어 둔 WidgetRow 만 읽는다.
//

import SwiftUI
import WidgetKit

struct RowsEntry: TimelineEntry {
    let date: Date
    let rows: [WidgetRow]
}

struct RowsProvider: TimelineProvider {
    func placeholder(in context: Context) -> RowsEntry { RowsEntry(date: .now, rows: WidgetRow.load()) }

    func getSnapshot(in context: Context, completion: @escaping (RowsEntry) -> Void) {
        completion(placeholder(in: context))
    }

    /// 앱이 줄을 바꿀 때마다 직접 다시 그리게 하므로 정해진 때가 없다.
    func getTimeline(in context: Context, completion: @escaping (Timeline<RowsEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

struct RowsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let rows: [WidgetRow]

    private var tint: Color {
        scheme == .dark ? Color(red: 0.239, green: 0.769, blue: 0.525) : Color(red: 0.102, green: 0.467, blue: 0.294)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(.background, for: .widget)
    }

    @ViewBuilder private var content: some View {
        if let first = rows.first {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 0) {
                    Text(first.title).font(.headline).lineLimit(first.value.isEmpty ? 2 : 1).widgetAccentable()
                    Text(first.value.isEmpty ? first.detail : first.value).font(.body).lineLimit(1)
                }
                .privacySensitive()
                .accessibilityElement(children: .combine)
            case .systemSmall:
                VStack(alignment: .leading, spacing: 4) {
                    label
                    Text(first.title).font(.headline).lineLimit(first.value.isEmpty ? 2 : 1)
                    if !first.value.isEmpty {
                        Text(first.value)
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    }
                    Spacer(minLength: 0)
                    Text(first.detail).font(.body).foregroundStyle(.secondary).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
            default:
                VStack(alignment: .leading, spacing: 5) {
                    label
                    ForEach(rows.prefix(family == .systemLarge ? 7 : 3), id: \.id) { row in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(row.title).font(.body.weight(.semibold)).lineLimit(1)
                                // 중간 칸은 본문 크기 세 줄이면 꽉 찬다. 아이가 셋이면 이자 줄을 뺀다.
                                if !row.detail.isEmpty, family == .systemLarge || rows.count <= 2 {
                                    Text(row.detail).font(.body).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Text(row.value)
                                .font(.system(.body, design: .rounded, weight: .bold))
                                .monospacedDigit().lineLimit(1).layoutPriority(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } else {
            Text("등록된 자녀가 없어요")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }

    private var label: some View {
        Text("지갑 잔액")
            .font(.body.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .widgetAccentable()
    }
}

@main
struct AllowanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AllowanceWidget", provider: RowsProvider()) { entry in
            RowsWidgetView(rows: entry.rows)
                .widgetURL(entry.rows.first.map { URL(string: "com.family.familybank://widget/\($0.id)")! })
        }
        .configurationDisplayName("지갑 잔액")
        .description("앱을 열지 않고 홈 화면에서 아이의 잔액을 바로 확인해요.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
