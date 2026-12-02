import SwiftUI
import DailyTaskKit

/// 顶部日期块：大号星期 + 红点 + 右侧两行小字日期，两边小箭头翻日期。
struct DateBarView<Trailing: View>: View {
    @ObservedObject var model: AppModel
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            chevron(.caretLeft, label: "前一天") { model.step(-1) }

            Button {
                model.isCalendarOpen.toggle()
            } label: {
                Text(model.isViewingToday ? "今天" : model.viewDate.weekdayTitle)
                    .font(Typo.hero)
                    .foregroundStyle(Palette.ink)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("点开日历")

            chevron(.caretRight, label: "后一天") { model.step(1) }

            Spacer(minLength: 8)

            trailing
        }
    }

    private func chevron(_ symbol: PhIcon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(icon: symbol, size: 13, color: Palette.tertiary)
                .frame(width: 16, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// 小日历。周一开头，有记录的日子点一个灰点，今天用红圈。
struct CalendarPanel: View {
    let today: DayKey
    let selected: DayKey
    let hasRecord: (DayKey) -> Bool
    let onPick: (DayKey) -> Void
    let onToday: () -> Void

    @State private var monthAnchor: DayKey

    init(
        today: DayKey,
        selected: DayKey,
        hasRecord: @escaping (DayKey) -> Bool,
        onPick: @escaping (DayKey) -> Void,
        onToday: @escaping () -> Void
    ) {
        self.today = today
        self.selected = selected
        self.hasRecord = hasRecord
        self.onPick = onPick
        self.onToday = onToday
        _monthAnchor = State(initialValue: CalendarPanel.monthStart(of: selected))
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }()

    private static let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Icon(icon: .caretLeft, size: 12, color: Palette.tertiary)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(monthTitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .monospacedDigit()
                Spacer()
                Button { shiftMonth(1) } label: {
                    Icon(icon: .caretRight, size: 12, color: Palette.tertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            HStack(spacing: 2) {
                ForEach(Self.weekdayNames, id: \.self) { name in
                    Text(name)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Palette.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    if let day = cell {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 28)
                    }
                }
            }

            HStack {
                Button("回到今天") { onToday() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(selected == today ? Palette.tertiary : Palette.accent)
                    .disabled(selected == today)
                Spacer()
                Text("有记录的日子带小点")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.tertiary)
            }
            .padding(.top, 4)
            .padding(.horizontal, 4)
        }
        .padding(12)
        .frame(width: 260)
    }

    private func dayCell(_ day: DayKey) -> some View {
        let isSelected = day == selected
        let isToday = day == today
        return Button {
            onPick(day)
        } label: {
            ZStack {
                if isSelected {
                    Circle().fill(Palette.ink)
                } else if isToday {
                    Circle().strokeBorder(Palette.accent, lineWidth: 1)
                }
                Text("\(dayNumber(day))")
                    .font(.system(size: 12))
                    .foregroundStyle(
                        isSelected ? Palette.paper : (isToday ? Palette.accent : Palette.ink)
                    )
                    .monospacedDigit()
                if hasRecord(day), !isSelected {
                    Circle()
                        .fill(Palette.tertiary)
                        .frame(width: 3, height: 3)
                        .offset(y: 9)
                }
            }
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.displayTitle)
    }

    // MARK: - 计算

    private var monthTitle: String {
        let parts = monthAnchor.rawValue.split(separator: "-")
        let month = Int(parts[1]) ?? 1
        let year = Int(parts[0]) ?? 2026
        return "\(year) 年 \(month) 月"
    }

    private var cells: [DayKey?] {
        guard let first = Self.calendar.date(from: DateComponents(
            year: Int(monthAnchor.rawValue.prefix(4)),
            month: Int(monthAnchor.rawValue.dropFirst(5).prefix(2)),
            day: 1
        )) else { return [] }
        let weekday = Self.calendar.component(.weekday, from: first)
        let leading = (weekday + 5) % 7
        let range = Self.calendar.range(of: .day, in: .month, for: first) ?? 1..<29
        var result: [DayKey?] = Array(repeating: nil, count: leading)
        for dayNumber in range {
            result.append(monthAnchor.adding(days: dayNumber - 1, calendar: Self.calendar))
        }
        while result.count % 7 != 0 { result.append(nil) }
        return result
    }

    private func dayNumber(_ day: DayKey) -> Int {
        Int(day.rawValue.suffix(2)) ?? 1
    }

    private func shiftMonth(_ delta: Int) {
        guard let date = Self.calendar.date(from: DateComponents(
            year: Int(monthAnchor.rawValue.prefix(4)),
            month: Int(monthAnchor.rawValue.dropFirst(5).prefix(2)),
            day: 1
        )), let moved = Self.calendar.date(byAdding: .month, value: delta, to: date)
        else { return }
        monthAnchor = Self.monthStart(of: DayKey(date: moved, calendar: Self.calendar))
    }

    static func monthStart(of day: DayKey) -> DayKey {
        let parts = day.rawValue.split(separator: "-")
        let year = parts.first.map(String.init) ?? "2026"
        let month = parts.count > 1 ? String(parts[1]) : "01"
        return DayKey(rawValue: "\(year)-\(month)-01") ?? day
    }
}
