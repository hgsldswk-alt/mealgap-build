import ActivityKit
import Foundation
import AppIntents
import UserNotifications
import WidgetKit

actor MealServices {
    static let shared = MealServices()
    private static let reminderOffsets = [0, 5, 15]
    private var lastWidgetSnapshot: MealWidgetSnapshot?
    private var running = false
    private var requested = false
    private var mayStart = false

    func sync(canStartActivity: Bool) async {
        guard !Launch.testing else { return }
        requested = true
        mayStart = mayStart || canStartActivity
        guard !running else { return }
        running = true
        while requested {
            requested = false
            let startAllowed = mayStart
            mayStart = false
            guard let state = try? await MealStore.shared.snapshot() else { continue }
            let now = Date()
            let access = try? await EntitlementVault.shared.open(at: now)
            let snapshot = MealWidgetSnapshot(start: state.active?.start, targetMinutes: state.active?.targetMinutes,
                                              fullAccess: Launch.isFree || access?.hasPro(at: now) == true,
                                              expires: Launch.isFree || access?.purchasedPro == true ? nil : access?.trialEnd,
                                              previews: state.active?.widgetPreviews ?? [])
            updateWidgets(snapshot)
            await updateActivities(state.active, snapshot: snapshot, canStart: startAllowed)
            await updateReminder(state, snapshot: snapshot)
        }
        running = false
    }

    private func updateWidgets(_ snapshot: MealWidgetSnapshot) {
        guard snapshot != lastWidgetSnapshot,
              let defaults = UserDefaults(suiteName: ExtraWidget.group),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: ExtraWidget.snapshotKey)
        lastWidgetSnapshot = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func updateActivities(_ active: ActiveInterval?, snapshot: MealWidgetSnapshot, canStart: Bool) async {
        let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        let now = Date()
        let eligible = active.flatMap {
            now >= $0.start && now.timeIntervalSince($0.start) < 8 * 3600 && enabled && snapshot.allows(.live, at: now) ? $0 : nil
        }
        var existing = false
        for activity in Activity<MealActivity>.activities {
            if let eligible, activity.attributes.intervalID == eligible.id, !existing,
               activity.activityState != .ended, activity.activityState != .dismissed {
                existing = true
                let next = MealActivity.ContentState(start: eligible.start, zone: eligible.zone)
                let stale = activityEnd(for: eligible, snapshot: snapshot)
                if activity.content.state != next || activity.content.staleDate != stale {
                    await activity.update(ActivityContent(state: next, staleDate: stale))
                }
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        if let eligible, !existing, canStart {
            let content = ActivityContent(state: MealActivity.ContentState(start: eligible.start, zone: eligible.zone),
                                          staleDate: activityEnd(for: eligible, snapshot: snapshot))
            _ = try? Activity.request(attributes: MealActivity(intervalID: eligible.id), content: content, pushType: nil)
        }
    }

    private func activityEnd(for active: ActiveInterval, snapshot: MealWidgetSnapshot) -> Date {
        let end = active.start.addingTimeInterval(8 * 3600)
        if snapshot.previews.contains(.live) { return end }
        return min(end, snapshot.expires ?? end)
    }

    private func updateReminder(_ state: MealState, snapshot: MealWidgetSnapshot) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.reminderOffsets.map(Self.reminderID))
        guard state.reminders, let active = state.active, let minutes = active.targetMinutes else { return }
        let target = active.start.addingTimeInterval(Double(minutes) * 60)
        for offset in Self.reminderOffsets {
            let delivery = target.addingTimeInterval(-Double(offset) * 60)
            if offset > 0 && active.advanceReminderPreview != true {
                guard state.advancedReminders == true, snapshot.fullAccess,
                      snapshot.expires.map({ delivery < $0 }) ?? true else { continue }
            }
            let remaining = delivery.timeIntervalSinceNow
            guard remaining > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = L.t("app.title")
            content.body = offset == 0 ? L.t("reminder.body") : L.f("reminder.advanceBody", offset)
            content.sound = .default
            content.userInfo = ["intervalID": active.id.uuidString]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, remaining), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.reminderID(offset), content: content, trigger: trigger))
        }
    }

    private static func reminderID(_ offset: Int) -> String { offset == 0 ? "meal-gap-target" : "meal-gap-target-\(offset)" }
}

struct StartMealIntent: AppIntent {
    static let title: LocalizedStringResource = "home.start"
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        do {
            let (_, change) = try await MealStore.shared.change(.start(now, nil, useDefault: true), now: now)
            await MealServices.shared.sync(canStartActivity: false)
            return .result(dialog: change == nil ? IntentDialog("home.running") : IntentDialog("intent.started"))
        } catch MealError.pro {
            return .result(dialog: IntentDialog("intent.limit"))
        }
    }
}

struct FinishMealIntent: AppIntent {
    static let title: LocalizedStringResource = "home.finish"
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        let (_, change) = try await MealStore.shared.change(.finish(now, "shortcut"), now: now)
        await MealServices.shared.sync(canStartActivity: false)
        return .result(dialog: change == nil ? IntentDialog("intent.idle") : IntentDialog("intent.finished"))
    }
}

struct ReadMealIntent: AppIntent {
    static let title: LocalizedStringResource = "intent.read"
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let active = try await MealStore.shared.snapshot().active else { return .result(dialog: IntentDialog("intent.idle")) }
        let seconds = Date().timeIntervalSince(active.start)
        if seconds < 0 { return .result(dialog: IntentDialog("home.clock")) }
        let duration = L.duration(seconds)
        return .result(dialog: IntentDialog("\(duration)"))
    }
}

struct MealShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartMealIntent(), phrases: ["Start a meal interval in \(.applicationName)"], shortTitle: "home.start", systemImageName: "play")
        AppShortcut(intent: FinishMealIntent(), phrases: ["End the meal interval in \(.applicationName)"], shortTitle: "home.finish", systemImageName: "stop")
        AppShortcut(intent: ReadMealIntent(), phrases: ["Check the meal interval in \(.applicationName)"], shortTitle: "intent.read", systemImageName: "clock")
    }
}
