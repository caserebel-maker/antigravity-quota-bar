import AppKit
import SwiftUI

enum WidgetTheme: String, CaseIterable {
    case aurora = "Aurora"
    case midnight = "Midnight"
    case sunset = "Sunset"
    case emerald = "Emerald"

    var colors: [Color] {
        switch self {
        case .aurora:
            return [
                Color(red: 0.36, green: 0.30, blue: 0.68, opacity: 0.80),
                Color(red: 0.30, green: 0.33, blue: 0.56, opacity: 0.72),
                Color(red: 0.38, green: 0.44, blue: 0.60, opacity: 0.68)
            ]
        case .midnight:
            return [
                Color(red: 0.11, green: 0.13, blue: 0.20, opacity: 0.90),
                Color(red: 0.14, green: 0.17, blue: 0.26, opacity: 0.86)
            ]
        case .sunset:
            return [
                Color(red: 0.55, green: 0.24, blue: 0.42, opacity: 0.82),
                Color(red: 0.42, green: 0.28, blue: 0.48, opacity: 0.76),
                Color(red: 0.52, green: 0.38, blue: 0.34, opacity: 0.70)
            ]
        case .emerald:
            return [
                Color(red: 0.10, green: 0.35, blue: 0.38, opacity: 0.82),
                Color(red: 0.15, green: 0.28, blue: 0.40, opacity: 0.78)
            ]
        }
    }
}

struct QuotaRingItem: Identifiable {
    let id: String
    let title: String
    let outerRemainingPct: Double // Week
    let outerResetText: String
    let outerAccent: Color
    let innerRemainingPct: Double? // 5h (optional)
    let innerResetText: String?
    let innerAccent: Color?
}

final class QuotaWidgetState: ObservableObject {
    @Published var rings: [QuotaRingItem] = []
    @Published var claude5hResetsAt: Date?
    @Published var isOnline: Bool = false
    @Published var isRefreshing: Bool = false
    @Published var lastUpdated: Date = Date()
    @Published var now: Date = Date()

    @Published var theme: WidgetTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "agqWidgetTheme") }
    }
    @Published var renewalDay: Int {
        didSet { UserDefaults.standard.set(renewalDay, forKey: "agqRenewalDay") }
    }
    @Published var planName: String {
        didSet { UserDefaults.standard.set(planName, forKey: "agqPlanName") }
    }
    @Published var gptRenewalDay: Int {
        didSet { UserDefaults.standard.set(gptRenewalDay, forKey: "agqGptRenewalDay") }
    }
    @Published var gptPlanName: String {
        didSet { UserDefaults.standard.set(gptPlanName, forKey: "agqGptPlanName") }
    }
    @Published var gemini1RenewalDay: Int {
        didSet { UserDefaults.standard.set(gemini1RenewalDay, forKey: "agqGemini1RenewalDay") }
    }
    @Published var gemini1PlanName: String {
        didSet { UserDefaults.standard.set(gemini1PlanName, forKey: "agqGemini1PlanName") }
    }
    @Published var gemini2RenewalDay: Int {
        didSet { UserDefaults.standard.set(gemini2RenewalDay, forKey: "agqGemini2RenewalDay") }
    }
    @Published var gemini2PlanName: String {
        didSet { UserDefaults.standard.set(gemini2PlanName, forKey: "agqGemini2PlanName") }
    }
    @Published var grokRenewalDay: Int {
        didSet { UserDefaults.standard.set(grokRenewalDay, forKey: "agqGrokRenewalDay") }
    }
    @Published var grokPlanName: String {
        didSet { UserDefaults.standard.set(grokPlanName, forKey: "agqGrokPlanName") }
    }
    @Published var isPinned: Bool {
        didSet { UserDefaults.standard.set(isPinned, forKey: "agqIsPinned") }
    }

    private var clockTimer: Timer?
    private var lastCheckedDayKey: String = ""
    private let kanzaicoatSignupCutoff = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10))

    init() {
        let savedTheme = UserDefaults.standard.string(forKey: "agqWidgetTheme") ?? WidgetTheme.aurora.rawValue
        self.theme = WidgetTheme(rawValue: savedTheme) ?? .aurora
        let savedDay = UserDefaults.standard.integer(forKey: "agqRenewalDay")
        self.renewalDay = (1...31).contains(savedDay) ? savedDay : 30
        self.planName = UserDefaults.standard.string(forKey: "agqPlanName") ?? "Claude Pro"
        let savedGptDay = UserDefaults.standard.integer(forKey: "agqGptRenewalDay")
        self.gptRenewalDay = (1...31).contains(savedGptDay) ? savedGptDay : 29
        self.gptPlanName = UserDefaults.standard.string(forKey: "agqGptPlanName") ?? "GPT Plus"
        let savedGem1Day = UserDefaults.standard.integer(forKey: "agqGemini1RenewalDay")
        self.gemini1RenewalDay = (1...31).contains(savedGem1Day) ? savedGem1Day : 26
        self.gemini1PlanName = UserDefaults.standard.string(forKey: "agqGemini1PlanName") ?? "Gemini (tumyen)"
        let savedGem2Day = UserDefaults.standard.integer(forKey: "agqGemini2RenewalDay")
        self.gemini2RenewalDay = (1...31).contains(savedGem2Day) ? savedGem2Day : 9
        self.gemini2PlanName = UserDefaults.standard.string(forKey: "agqGemini2PlanName") ?? "Gemini (kanzaicoat)"
        let savedGrokDay = UserDefaults.standard.integer(forKey: "agqGrokRenewalDay")
        self.grokRenewalDay = (1...31).contains(savedGrokDay) ? savedGrokDay : 4
        self.grokPlanName = UserDefaults.standard.string(forKey: "agqGrokPlanName") ?? "Grok"
        self.isPinned = UserDefaults.standard.object(forKey: "agqIsPinned") as? Bool ?? false

        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.now = Date()
            self.checkNotificationsIfNeeded()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.checkNotificationsIfNeeded()
        }
    }

    func checkNotificationsIfNeeded() {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let todayKey = df.string(from: now)
        guard todayKey != lastCheckedDayKey else { return }
        lastCheckedDayKey = todayKey

        let subs: [(id: String, name: String, day: Int, after: Date?)] = [
            ("claude", planName, renewalDay, nil),
            ("gpt", gptPlanName, gptRenewalDay, nil),
            ("gemini1", gemini1PlanName, gemini1RenewalDay, nil),
            ("gemini2", gemini2PlanName, gemini2RenewalDay, kanzaicoatSignupCutoff),
            ("grok", grokPlanName, grokRenewalDay, nil)
        ]

        for sub in subs {
            let days = daysUntilRenewal(forDay: sub.day, afterSignupDate: sub.after)
            guard days == 7 || days == 3 || days == 0 else { continue }

            let targetDateStr = df.string(from: nextRenewalDate(forDay: sub.day, afterSignupDate: sub.after))
            let sentKey = "agqNotif_\(sub.id)_\(targetDateStr)_d\(days)"
            if UserDefaults.standard.bool(forKey: sentKey) { continue }
            UserDefaults.standard.set(true, forKey: sentKey)

            let dateDisplay = renewalDateFormatted(forDay: sub.day, afterSignupDate: sub.after)
            let bodyText = days == 0
                ? "\(sub.name) ครบกำหนดต่ออายุวันนี้ (\(dateDisplay))"
                : "\(sub.name) จะต่ออายุวันที่ \(dateDisplay) (เหลืออีก \(days) วัน)"

            sendMacNotification(title: "🔔 แจ้งเตือนต่ออายุ \(sub.name)", body: bodyText)
        }
    }

    private func sendMacNotification(title: String, body: String) {
        let safeTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let safeBody = body.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display notification \"\(safeBody)\" with title \"\(safeTitle)\" sound name \"Glass\""
        DispatchQueue.global(qos: .utility).async {
            let task = Process()
            task.launchPath = "/usr/bin/osascript"
            task.arguments = ["-e", script]
            try? task.run()
        }
    }

    func cycleTheme() {
        let all = WidgetTheme.allCases
        if let idx = all.firstIndex(of: theme) {
            theme = all[(idx + 1) % all.count]
        }
    }

    func nextRenewalDate(forDay day: Int, afterSignupDate: Date? = nil) -> Date {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let minStart = max(todayStart, afterSignupDate.map { cal.startOfDay(for: $0) } ?? todayStart)
        let comps = cal.dateComponents([.year, .month], from: minStart)
        guard let year = comps.year, let month = comps.month else { return minStart }

        func dateFor(year y: Int, month m: Int) -> Date? {
            var dc = DateComponents()
            dc.year = y
            dc.month = m
            dc.day = 1
            guard let firstOfMonth = cal.date(from: dc),
                  let range = cal.range(of: .day, in: .month, for: firstOfMonth) else { return nil }
            dc.day = min(day, range.count)
            return cal.date(from: dc)
        }

        if let candidate = dateFor(year: year, month: month), candidate >= minStart {
            return candidate
        }
        let nextMonth = month == 12 ? 1 : month + 1
        let nextYear = month == 12 ? year + 1 : year
        return dateFor(year: nextYear, month: nextMonth) ?? minStart
    }

    func daysUntilRenewal(forDay day: Int, afterSignupDate: Date? = nil) -> Int {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let targetStart = cal.startOfDay(for: nextRenewalDate(forDay: day, afterSignupDate: afterSignupDate))
        return cal.dateComponents([.day], from: todayStart, to: targetStart).day ?? 0
    }

    func renewalDateFormatted(forDay day: Int, afterSignupDate: Date? = nil) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, d MMM"
        return df.string(from: nextRenewalDate(forDay: day, afterSignupDate: afterSignupDate))
    }

    func renewalCountdownText(forDay day: Int, afterSignupDate: Date? = nil) -> String {
        let days = daysUntilRenewal(forDay: day, afterSignupDate: afterSignupDate)
        if days <= 0 { return "วันนี้!" }
        return "อีก \(days) วัน"
    }

    var fiveHourHeaderText: String {
        guard let target = claude5hResetsAt else { return "Claude & AI" }
        let diff = Int(target.timeIntervalSince(now))
        if diff <= 0 { return "Claude 5h Ready" }
        let h = diff / 3600
        let m = (diff % 3600) / 60
        return String(format: "Reset %02d:%02d", h, m)
    }

    func formatTimeLine(_ date: Date?) -> String {
        guard let date = date else { return "--:--" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }

    func clockString(timeZoneId: String) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: timeZoneId)
        df.dateFormat = "HH:mm"
        return df.string(from: now)
    }
}

struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct CompactRingCell: View {
    let item: QuotaRingItem

    var body: some View {
        VStack(spacing: 5) {
            Text(item.title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.90))
                .lineLimit(1)

            ZStack {
                // Outer ring (Week)
                Circle()
                    .stroke(Color.white.opacity(0.16), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.0, min(1.0, item.outerRemainingPct / 100.0))))
                    .stroke(item.outerAccent, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.45), value: item.outerRemainingPct)

                // Inner ring (5h)
                if let innerPct = item.innerRemainingPct, let innerColor = item.innerAccent {
                    Circle()
                        .stroke(Color.white.opacity(0.12), lineWidth: 5)
                        .frame(width: 52, height: 52)
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0.0, min(1.0, innerPct / 100.0))))
                        .stroke(innerColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .frame(width: 52, height: 52)
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.45), value: innerPct)

                    VStack(spacing: 0) {
                        Text("\(Int(round(innerPct)))%")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundColor(innerColor)
                        Text("\(Int(round(item.outerRemainingPct)))%")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundColor(item.outerAccent)
                    }
                } else {
                    VStack(spacing: -2) {
                        HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                            Text("\(Int(round(item.outerRemainingPct)))")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("%")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                        }
                        Text("left")
                            .font(.system(size: 7.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.62))
                    }
                }
            }
            .frame(width: 68, height: 68)

            VStack(spacing: 1) {
                if let innerReset = item.innerResetText {
                    Text("5h \(innerReset)")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor((item.innerAccent ?? .white).opacity(0.88))
                        .lineLimit(1)
                }
                Text("Wk \(item.outerResetText)")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundColor(item.outerAccent.opacity(0.85))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct RenewalPillButton: View {
    let icon: String
    let label: String
    let dateText: String
    let countdownText: String
    let daysLeft: Int
    let action: () -> Void

    var body: some View {
        let isUrgent = daysLeft <= 3
        let isWarning = daysLeft <= 7

        Button(action: action) {
            HStack(spacing: 4) {
                Text("\(icon) \(label) • \(dateText)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 4)

                Text(countdownText)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(
                        isUrgent ? Color(red: 1.0, green: 0.72, blue: 0.38) :
                        (isWarning ? Color(red: 1.0, green: 0.90, blue: 0.55) : Color(red: 0.68, green: 0.86, blue: 1.0))
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isUrgent ? Color.orange.opacity(0.20) : (isWarning ? Color.yellow.opacity(0.12) : Color.white.opacity(0.12)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(isUrgent ? Color.orange.opacity(0.65) : (isWarning ? Color.yellow.opacity(0.45) : Color.white.opacity(0.22)), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

struct UnifiedQuotaWidgetView: View {
    @ObservedObject var state: QuotaWidgetState
    let onRefresh: () -> Void
    let onTogglePin: () -> Void
    let onEditClaudeRenewal: () -> Void
    let onEditGptRenewal: () -> Void
    let onEditGemini1Renewal: () -> Void
    let onEditGemini2Renewal: () -> Void
    let onEditGrokRenewal: () -> Void
    let onOpenMenu: () -> Void

    private let kanzaicoatStartDate = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10))

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {

        VStack(spacing: 10) {
            // Top Header
            HStack(spacing: 5) {
                Text(state.fiveHourHeaderText)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.92))

                Spacer()

                Button(action: onRefresh) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(state.isOnline ? Color(red: 0.30, green: 0.88, blue: 0.48) : Color.orange)
                            .frame(width: 5.5, height: 5.5)
                        Text(state.isRefreshing ? "Sync..." : (state.isOnline ? "Online" : "Cached"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.92))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                            .overlay(
                                Capsule()
                                    .stroke(state.isOnline ? Color(red: 0.30, green: 0.88, blue: 0.48).opacity(0.45) : Color.orange.opacity(0.45), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)

                Button(action: onTogglePin) {
                    Image(systemName: state.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(state.isPinned ? Color(red: 1.0, green: 0.84, blue: 0.45) : .white.opacity(0.70))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(state.isPinned ? 0.18 : 0.08)))
                }
                .buttonStyle(.plain)

                Button(action: onOpenMenu) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.75))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }

            // All Quotas as Compact Rings
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(state.rings) { item in
                    CompactRingCell(item: item)
                }
            }

            // Renewal Reminder Bars (Claude, GPT, Gemini x2 & Grok)
            VStack(spacing: 5) {
                RenewalPillButton(
                    icon: "🟠",
                    label: state.planName,
                    dateText: state.renewalDateFormatted(forDay: state.renewalDay),
                    countdownText: state.renewalCountdownText(forDay: state.renewalDay),
                    daysLeft: state.daysUntilRenewal(forDay: state.renewalDay),
                    action: onEditClaudeRenewal
                )
                RenewalPillButton(
                    icon: "⚪️",
                    label: state.gptPlanName,
                    dateText: state.renewalDateFormatted(forDay: state.gptRenewalDay),
                    countdownText: state.renewalCountdownText(forDay: state.gptRenewalDay),
                    daysLeft: state.daysUntilRenewal(forDay: state.gptRenewalDay),
                    action: onEditGptRenewal
                )
                RenewalPillButton(
                    icon: "🔵",
                    label: state.gemini1PlanName,
                    dateText: state.renewalDateFormatted(forDay: state.gemini1RenewalDay),
                    countdownText: state.renewalCountdownText(forDay: state.gemini1RenewalDay),
                    daysLeft: state.daysUntilRenewal(forDay: state.gemini1RenewalDay),
                    action: onEditGemini1Renewal
                )
                RenewalPillButton(
                    icon: "🔵",
                    label: state.gemini2PlanName,
                    dateText: state.renewalDateFormatted(forDay: state.gemini2RenewalDay, afterSignupDate: kanzaicoatStartDate),
                    countdownText: state.renewalCountdownText(forDay: state.gemini2RenewalDay, afterSignupDate: kanzaicoatStartDate),
                    daysLeft: state.daysUntilRenewal(forDay: state.gemini2RenewalDay, afterSignupDate: kanzaicoatStartDate),
                    action: onEditGemini2Renewal
                )
                RenewalPillButton(
                    icon: "🩷",
                    label: state.grokPlanName,
                    dateText: state.renewalDateFormatted(forDay: state.grokRenewalDay),
                    countdownText: state.renewalCountdownText(forDay: state.grokRenewalDay),
                    daysLeft: state.daysUntilRenewal(forDay: state.grokRenewalDay),
                    action: onEditGrokRenewal
                )
            }

            // Compact Dual Clocks
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("Bangkok")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.68))
                    Text(state.clockString(timeZoneId: "Asia/Bangkok"))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1, height: 24)

                VStack(spacing: 0) {
                    Text("London")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.68))
                    Text(state.clockString(timeZoneId: "Europe/London"))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
            }

            // Footer
            HStack {
                Button(action: { state.cycleTheme() }) {
                    Text("🎨 \(state.theme.rawValue) ›")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.76))
                }
                .buttonStyle(.plain)

                Spacer()

                Text("updated \(state.formatTimeLine(state.lastUpdated))")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.66))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 286)
        .background(
            ZStack {
                GlassBackground()
                LinearGradient(
                    gradient: Gradient(colors: state.theme.colors),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.26), lineWidth: 1)
        )
    }
}

class DraggableWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
