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

struct OtherQuotaRow: Identifiable {
    let id: String
    let label: String
    let remainingPct: Double
    let resetText: String
    let accent: Color
}

final class QuotaWidgetState: ObservableObject {
    @Published var claude5hUsedPct: Double = 0
    @Published var claude5hResetsAt: Date?
    @Published var claude7dUsedPct: Double = 0
    @Published var claude7dResetsAt: Date?
    @Published var hasClaudeData: Bool = false
    @Published var otherQuotas: [OtherQuotaRow] = []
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
    @Published var isPinned: Bool {
        didSet { UserDefaults.standard.set(isPinned, forKey: "agqIsPinned") }
    }

    private var clockTimer: Timer?

    init() {
        let savedTheme = UserDefaults.standard.string(forKey: "agqWidgetTheme") ?? WidgetTheme.aurora.rawValue
        self.theme = WidgetTheme(rawValue: savedTheme) ?? .aurora
        let savedDay = UserDefaults.standard.integer(forKey: "agqRenewalDay")
        self.renewalDay = (1...31).contains(savedDay) ? savedDay : 30
        self.planName = UserDefaults.standard.string(forKey: "agqPlanName") ?? "Pro"
        self.isPinned = UserDefaults.standard.object(forKey: "agqIsPinned") as? Bool ?? false

        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.now = Date()
        }
    }

    func cycleTheme() {
        let all = WidgetTheme.allCases
        if let idx = all.firstIndex(of: theme) {
            theme = all[(idx + 1) % all.count]
        }
    }

    // MARK: - Renewal Date Calculation
    var nextRenewalDate: Date {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let comps = cal.dateComponents([.year, .month], from: todayStart)
        guard let year = comps.year, let month = comps.month else { return todayStart }

        func dateFor(year y: Int, month m: Int) -> Date? {
            var dc = DateComponents()
            dc.year = y
            dc.month = m
            dc.day = 1
            guard let firstOfMonth = cal.date(from: dc),
                  let range = cal.range(of: .day, in: .month, for: firstOfMonth) else { return nil }
            dc.day = min(renewalDay, range.count)
            return cal.date(from: dc)
        }

        if let candidate = dateFor(year: year, month: month), candidate >= todayStart {
            return candidate
        }
        let nextMonth = month == 12 ? 1 : month + 1
        let nextYear = month == 12 ? year + 1 : year
        return dateFor(year: nextYear, month: nextMonth) ?? todayStart
    }

    var daysUntilRenewal: Int {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let targetStart = cal.startOfDay(for: nextRenewalDate)
        return cal.dateComponents([.day], from: todayStart, to: targetStart).day ?? 0
    }

    var renewalDateFormatted: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, d MMM"
        return df.string(from: nextRenewalDate)
    }

    var renewalCountdownText: String {
        let days = daysUntilRenewal
        if days <= 0 { return "วันนี้!" }
        return "อีก \(days) วัน"
    }

    // MARK: - Time Formatters
    var fiveHourCountdownText: String {
        guard let target = claude5hResetsAt else { return "--:--" }
        let diff = Int(target.timeIntervalSince(now))
        if diff <= 0 { return "Ready" }
        let h = diff / 3600
        let m = (diff % 3600) / 60
        return String(format: "%02d:%02d", h, m)
    }

    func formatDateLine(_ date: Date?) -> String {
        guard let date = date else { return "-" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, d MMM"
        return df.string(from: date)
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

// MARK: - SwiftUI Views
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

struct UsageRingView: View {
    let title: String
    let usedPct: Double
    let ringColor: Color
    let dateLine: String
    let timeLine: String

    var body: some View {
        VStack(spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.0)
                .foregroundColor(.white.opacity(0.75))

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.0, min(1.0, usedPct / 100.0))))
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.45), value: usedPct)

                VStack(spacing: -2) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(Int(round(usedPct)))")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("%")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    Text("used")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.65))
                }
            }
            .frame(width: 88, height: 88)

            VStack(spacing: 1) {
                Text(dateLine)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                Text(timeLine)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.68))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct UnifiedQuotaWidgetView: View {
    @ObservedObject var state: QuotaWidgetState
    let onRefresh: () -> Void
    let onTogglePin: () -> Void
    let onEditRenewal: () -> Void
    let onOpenMenu: () -> Void

    var body: some View {
        let daysLeft = state.daysUntilRenewal
        let isUrgent = daysLeft <= 3

        VStack(spacing: 12) {
            // Top Header
            HStack(spacing: 6) {
                let countdown = state.fiveHourCountdownText
                Text(countdown == "Ready" ? "5h Ready" : "Reset in \(countdown)")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.92))

                Spacer()

                Button(action: onRefresh) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(state.isOnline ? Color(red: 0.30, green: 0.88, blue: 0.48) : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(state.isRefreshing ? "Sync..." : (state.isOnline ? "Online" : "Cached"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.92))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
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
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(state.isPinned ? Color(red: 1.0, green: 0.84, blue: 0.45) : .white.opacity(0.70))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(state.isPinned ? 0.18 : 0.08)))
                }
                .buttonStyle(.plain)
                .help("ปักหมุดค้างไว้บนหน้าจอ (Pin on Desktop)")

                Button(action: onOpenMenu) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }

            // Claude Pro Circular Rings
            HStack(spacing: 12) {
                UsageRingView(
                    title: "5-HOUR",
                    usedPct: state.claude5hUsedPct,
                    ringColor: Color(red: 0.62, green: 0.66, blue: 1.0),
                    dateLine: state.formatDateLine(state.claude5hResetsAt),
                    timeLine: state.formatTimeLine(state.claude5hResetsAt)
                )

                UsageRingView(
                    title: "7-DAY",
                    usedPct: state.claude7dUsedPct,
                    ringColor: Color(red: 0.98, green: 0.60, blue: 0.22),
                    dateLine: state.formatDateLine(state.claude7dResetsAt),
                    timeLine: state.formatTimeLine(state.claude7dResetsAt)
                )
            }

            // Renewal Reminder Bar
            Button(action: onEditRenewal) {
                HStack(spacing: 6) {
                    Text("💳 \(state.planName) • ต่ออายุ \(state.renewalDateFormatted)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(state.renewalCountdownText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(isUrgent ? Color(red: 1.0, green: 0.84, blue: 0.45) : Color(red: 0.68, green: 0.86, blue: 1.0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(isUrgent ? Color.orange.opacity(0.18) : Color.white.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(isUrgent ? Color.orange.opacity(0.60) : Color.white.opacity(0.22), lineWidth: 1)
                        )
                )
            }
            .buttonStyle(.plain)

            // Other Quotas (Codex, Grok, Gemini if online)
            if !state.otherQuotas.isEmpty {
                VStack(spacing: 5) {
                    ForEach(state.otherQuotas) { row in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(row.accent)
                                .frame(width: 6, height: 6)
                            Text(row.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.white.opacity(0.88))
                                .frame(width: 82, alignment: .leading)
                                .lineLimit(1)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.14))
                                    Capsule()
                                        .fill(row.accent)
                                        .frame(width: max(2, geo.size.width * CGFloat(max(0, min(1, row.remainingPct / 100.0)))))
                                }
                            }
                            .frame(height: 5)

                            Text("\(Int(round(row.remainingPct)))%\(row.resetText)")
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundColor(.white.opacity(0.88))
                                .frame(width: 78, alignment: .trailing)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                    }
                }
            }

            // Dual Clocks
            HStack(spacing: 0) {
                VStack(spacing: 1) {
                    Text("Bangkok")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.70))
                    Text(state.clockString(timeZoneId: "Asia/Bangkok"))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1, height: 32)

                VStack(spacing: 1) {
                    Text("London")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.70))
                    Text(state.clockString(timeZoneId: "Europe/London"))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
            }

            // Footer
            HStack {
                Button(action: { state.cycleTheme() }) {
                    Text("🎨 \(state.theme.rawValue) ›")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.78))
                }
                .buttonStyle(.plain)

                Spacer()

                Text("updated \(state.formatTimeLine(state.lastUpdated))")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.68))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 318)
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
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.26), lineWidth: 1)
        )
    }
}

class DraggableWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
