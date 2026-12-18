import XCTest
@testable import FamilyBank

/// 용돈 주는 날 알림은 고른 요일 가운데 가장 가까운 날, 정한 시각에 울린다.
final class ComebackReminderTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }

    func testNextFireIsTheNearestChosenWeekday() {
        // 2026-12-18 은 금요일. 일요일(1) 오전 10시 → 12-20.
        let friday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12))!
        XCTAssertEqual(ComebackReminder.nextFire(after: friday, minutes: 10 * 60, weekdays: [1], calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 10)))
        // 금요일(6) 도 고르면 오늘은 지났으니 다음 금요일보다 일요일이 먼저다.
        XCTAssertEqual(ComebackReminder.nextFire(after: friday, minutes: 10 * 60, weekdays: [1, 6], calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 10)))
        XCTAssertNil(ComebackReminder.nextFire(after: friday, minutes: 10 * 60, weekdays: [], calendar: calendar))
    }
}
