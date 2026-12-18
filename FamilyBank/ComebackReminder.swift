import SwiftUI
import SwiftData
import UserNotifications

/// 용돈 주는 날(정한 요일 · 시각)에 부모를 다시 부르는 알림 — 기기 안에서만 예약한다(서버 없음). 무료 기능이라 요금제 게이트가 없다.
/// 본문은 예약할 때 아이 이름으로 만들고, 앱이 뒤로 갈 때 · 설정이 바뀔 때 다시 예약한다.
/// 아이가 없거나 이 기기가 자녀 폰이면 보내지 않는다.
enum ComebackReminder {
    static let onKey = "comeback.on"
    /// 자정부터 센 분.
    static let timeKey = "comeback.minutes"
    /// 울릴 요일. "1" (1 = 일요일 … 7 = 토요일).
    static let weekdaysKey = "comeback.weekdays"
    static let defaultMinutes = 10 * 60
    static let defaultWeekdays = "1"
    private static let idPrefix = "comeback."
    /// 아이 이름을 읽을 장부. 앱이 켜질 때 넣는다.
    @MainActor static var container: ModelContainer?

    static func weekdays(_ raw: String) -> Set<Int> {
        Set(raw.split(separator: ",").compactMap { Int($0) }.filter { (1...7).contains($0) })
    }

    /// 다음에 울릴 시각. 요일이 비면 nil.
    static func nextFire(after now: Date, minutes: Int, weekdays: Set<Int>, calendar: Calendar = .current) -> Date? {
        weekdays.compactMap { day in
            calendar.nextDate(after: now, matching: DateComponents(hour: minutes / 60, minute: minutes % 60, weekday: day),
                              matchingPolicy: .nextTime)
        }.min()
    }

    /// 켜져 있으면 지금 아이들 이름으로 다시 예약하고, 꺼져 있으면 지운다.
    @MainActor static func refresh() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (1...7).map { idPrefix + "\($0)" })
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: onKey),
              (defaults.string(forKey: KidModeStorage.key) ?? "").isEmpty,
              let container else { return }
        let names = FamilyBankLibrary.children(in: container, context: container.mainContext).map(\.name)
        guard !names.isEmpty else { return }
        let minutes = defaults.object(forKey: timeKey) as? Int ?? defaultMinutes
        let days = weekdays(defaults.string(forKey: weekdaysKey) ?? defaultWeekdays)

        let content = UNMutableNotificationContent()
        content.title = String(localized: "오늘은 용돈 주는 날이에요")
        content.body = String(localized: "\(names.formatted(.list(type: .and)))의 지갑에 용돈을 넣어 주세요.")
        content.sound = .default

        for day in days {
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60, weekday: day), repeats: true)
            center.add(UNNotificationRequest(identifier: idPrefix + "\(day)", content: content, trigger: trigger))
        }
    }
}

/// 앱이 앞에 있어도 배너를 보인다. 누르면 앱이 열린다.
final class ComebackReminderDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = ComebackReminderDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// 설정의 스위치 하나 + 요일 + 시각. 처음 켤 때 권한을 묻고, 막혀 있으면 설정 앱으로 가는 한 줄을 보인다.
struct ComebackReminderRows: View {
    let title: LocalizedStringKey
    @AppStorage(ComebackReminder.onKey) private var on = false
    @AppStorage(ComebackReminder.timeKey) private var minutes = ComebackReminder.defaultMinutes
    @AppStorage(ComebackReminder.weekdaysKey) private var weekdays = ComebackReminder.defaultWeekdays
    @State private var denied = false

    var body: some View {
        Toggle(title, isOn: $on)
            .onChange(of: on) { _, isOn in
                guard isOn else { return ComebackReminder.refresh() }
                Task {
                    let granted = (try? await UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert, .sound])) ?? false
                    denied = !granted
                    if !granted { on = false }
                    ComebackReminder.refresh()
                }
            }
            .task {
                let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                denied = on && status == .denied
            }
        if on {
            weekdayPicker
            DatePicker("시간", selection: time, displayedComponents: .hourAndMinute)
        }
        if denied {
            Button("알림이 꺼져 있어요. 설정에서 켜 주세요.") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.footnote)
        }
    }

    /// 요일 일곱 개. 이름은 시스템이 그 언어로 준다.
    private var weekdayPicker: some View {
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        let full = calendar.weekdaySymbols
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        let chosen = ComebackReminder.weekdays(weekdays)
        return HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let isOn = chosen.contains(day)
                Button {
                    var next = chosen
                    if isOn { next.remove(day) } else { next.insert(day) }
                    weekdays = next.sorted().map(String.init).joined(separator: ",")
                    ComebackReminder.refresh()
                } label: {
                    Text(symbols[day - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.15)),
                                    in: Capsule())
                        .foregroundStyle(isOn ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(full[day - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            ComebackReminder.refresh()
        }
    }
}
