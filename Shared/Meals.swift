import Foundation

struct ActiveInterval: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var start: Date
    var zone: String
    var templateID: UUID?
    var targetMinutes: Int?
    var bookID: UUID?
    var widgetPreviews: Set<ExtraWidget>?
    var advanceReminderPreview: Bool?
}

struct IntervalRecord: Codable, Equatable, Identifiable, Sendable {
    var active: ActiveInterval
    var end: Date
    var endZone: String
    var source: String
    var updated: Date
    var id: UUID { active.id }
    var duration: TimeInterval { end.timeIntervalSince(active.start) }
    var range: String {
        let showZone = active.zone != endZone || L.offset(active.start, zone: TimeZone(identifier: active.zone) ?? .current) != L.offset(end, zone: TimeZone(identifier: endZone) ?? .current)
        return L.f("range", L.date(active.start, zone: active.zone, includeZone: showZone), L.date(end, zone: endZone, includeZone: showZone))
    }
}

struct TimingTemplate: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var localName: String?
    var minutes: Int
    var imported: Bool
    var created: Date
    var title: String { localName ?? L.duration(Double(minutes) * 60) }
}

struct MealBook: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
}

struct MealState: Codable, Equatable, Sendable {
    static let freeRecordLimit = 5
    static let freeTemplateLimit = 3
    var active: ActiveInterval?
    var records: [IntervalRecord] = []
    var templates: [TimingTemplate] = []
    var selected: UUID?
    var reminders = false
    var revision = 0
    var milestoneSeen: Set<Int> = []
    var milestonePending: Int?
    var usedDays: Set<String> = []
    var reviewAttempted = false
    var coreReviewProgress: CoreReviewProgress?
    var books: [MealBook]?
    var selectedBook: UUID?
    var protectedRecords: Set<UUID>?
    var advancedReminders: Bool?
    var selectedTemplate: TimingTemplate? { templates.first { $0.id == selected } }
    var sorted: [IntervalRecord] { records.sorted { $0.end > $1.end } }
    var canReview: Bool { active == nil && records.count >= 3 && usedDays.count >= 3 && !reviewAttempted }
    var bookRecords: [IntervalRecord] { sorted.filter { $0.active.bookID == selectedBook } }
    func canCreateTemplate(pro: Bool) -> Bool { pro || templates.count < Self.freeTemplateLimit }

    func visibleRecords(at now: Date, zone: TimeZone) -> [IntervalRecord] {
        bookRecords.filter { isFreeHistory($0, at: now, zone: zone) }
    }

    func canStartRecord(pro: Bool, at now: Date, zone: TimeZone) -> Bool {
        pro || records.lazy.filter { isFreeHistory($0, at: now, zone: zone) }.prefix(Self.freeRecordLimit).count < Self.freeRecordLimit
    }

    private func isFreeHistory(_ record: IntervalRecord, at now: Date, zone: TimeZone) -> Bool {
        protectedRecords?.contains(record.id) == true || Self.isRecent(record.end, at: now, zone: zone)
    }

    static func isRecent(_ date: Date, at now: Date, zone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -6, to: today).map { date >= $0 } ?? true
    }
}

enum MealError: LocalizedError, Equatable {
    case storage, future, order, stale, invalidTemplate, duplicate, pro, runningBook, overlap(IntervalRecord)
    var errorDescription: String? { message }
    var message: String {
        switch self {
        case .storage: return L.t("error.storage")
        case .future: return L.t("error.future")
        case .order: return L.t("error.order")
        case .stale: return L.t("error.stale")
        case .invalidTemplate: return L.t("error.template")
        case .duplicate: return L.t("error.duplicate")
        case .pro: return L.t("error.pro")
        case .runningBook: return L.t("books.running")
        case .overlap(let record): return L.f("error.overlap", record.range)
        }
    }
}

enum MealAction: Sendable {
    case start(Date, UUID?, useDefault: Bool = false), finish(Date, String), discard(UUID)
    case replaceActive(ActiveInterval), complete(IntervalRecord, activeID: UUID?, editing: Bool), delete(UUID)
    case saveTemplate(TimingTemplate), importTemplate(Int), select(UUID?), deleteTemplate(UUID)
    case createBook(MealBook), selectBook(UUID?), advancedReminders(Bool?, preview: UUID? = nil), previewWidget(ExtraWidget, interval: UUID)
    case reminders(Bool), visit, dismissMilestone, review
}

extension MealState {
    mutating func apply(_ action: MealAction, now: Date, zone: TimeZone, pro: Bool = true) throws {
        let zoneID = zone.identifier
        switch action {
        case .start(let date, let templateID, let useDefault):
            guard active == nil else { return }
            guard canStartRecord(pro: pro, at: now, zone: zone) else { throw MealError.pro }
            let template = templates.first { $0.id == (useDefault ? selected : templateID) }
            let candidate = ActiveInterval(start: date, zone: zoneID, templateID: template?.id, targetMinutes: template?.minutes, bookID: selectedBook)
            try validate(candidate, through: now, now: now)
            active = candidate
        case .finish(let date, let source):
            guard let active else { return }
            try append(IntervalRecord(active: active, end: date, endZone: zoneID, source: source, updated: now), now: now)
            self.active = nil
            var calendar = Calendar.current
            calendar.timeZone = zone
            coreReviewProgress = .recording(coreReviewProgress, at: now, calendar: calendar)
        case .discard(let id):
            guard active?.id == id else { throw MealError.stale }
            active = nil
        case .replaceActive(let candidate):
            guard active?.id == candidate.id else { throw MealError.stale }
            try validate(candidate, through: now, now: now)
            active = candidate
        case .complete(var record, let activeID, let editing):
            if let activeID, active?.id != activeID { throw MealError.stale }
            if editing && !records.contains(where: { $0.id == record.id }) { throw MealError.stale }
            if !editing && activeID == nil && active != nil { throw MealError.stale }
            if !editing, activeID == nil {
                guard canStartRecord(pro: pro, at: now, zone: zone),
                      pro || Self.isRecent(record.end, at: now, zone: zone) else { throw MealError.pro }
                record.active.bookID = selectedBook
            }
            if editing, let active, record.active.bookID == active.bookID,
               record.end > active.start && record.active.start < now { throw MealError.stale }
            try append(record, now: now)
            if activeID != nil { active = nil }
            if !editing {
                var calendar = Calendar.current
                calendar.timeZone = zone
                coreReviewProgress = .recording(coreReviewProgress, at: now, calendar: calendar)
            }
        case .delete(let id):
            records.removeAll { $0.id == id }
            protectedRecords?.remove(id)
            if let count = milestonePending, records.count < count { milestonePending = nil }
        case .saveTemplate(let template):
            guard (1...10080).contains(template.minutes) else { throw MealError.invalidTemplate }
            if let index = templates.firstIndex(where: { $0.id == template.id }) {
                templates[index] = template
            } else {
                guard !template.imported, canCreateTemplate(pro: pro) else { throw MealError.pro }
                templates.append(template)
            }
        case .importTemplate(let minutes):
            guard (1...10080).contains(minutes) else { throw MealError.invalidTemplate }
            guard !templates.contains(where: { $0.imported && $0.minutes == minutes }) else { throw MealError.duplicate }
            guard canCreateTemplate(pro: pro) else { throw MealError.pro }
            templates.append(TimingTemplate(minutes: minutes, imported: true, created: now))
        case .createBook(let book):
            guard pro else { throw MealError.pro }
            guard active == nil else { throw MealError.runningBook }
            books = (books ?? []) + [book]
            selectedBook = book.id
        case .selectBook(let id):
            guard id != selectedBook else { return }
            guard active == nil else { throw MealError.runningBook }
            guard id == nil || books?.contains(where: { $0.id == id }) == true else { throw MealError.stale }
            selectedBook = id
        case .advancedReminders(let enabled, let preview):
            if let preview {
                guard active?.id == preview else { throw MealError.stale }
                active?.advanceReminderPreview = true
            } else if let enabled {
                guard !enabled || pro else { throw MealError.pro }
                advancedReminders = enabled
            }
        case .previewWidget(let widget, let interval):
            guard active?.id == interval else { throw MealError.stale }
            let previews = active?.widgetPreviews ?? []
            active?.widgetPreviews = previews.union([widget])
        case .select(let id):
            guard id == nil || templates.contains(where: { $0.id == id }) else { throw MealError.stale }
            selected = id
        case .deleteTemplate(let id):
            templates.removeAll { $0.id == id }
            if selected == id { selected = nil }
        case .reminders(let enabled): reminders = enabled
        case .visit: usedDays.insert(Self.day(now, zone: zone))
        case .dismissMilestone: milestonePending = nil
        case .review:
            guard canReview else { throw MealError.stale }
            reviewAttempted = true
        }
    }

    private func validate(_ candidate: ActiveInterval, through end: Date, now: Date, excluding id: UUID? = nil) throws {
        guard candidate.start <= now, end <= now else { throw MealError.future }
        if let conflict = records.first(where: {
            $0.id != id && $0.active.bookID == candidate.bookID && $0.active.start < end && $0.end > candidate.start
        }) {
            throw MealError.overlap(conflict)
        }
    }

    private mutating func append(_ record: IntervalRecord, now: Date) throws {
        guard record.end > record.active.start else { throw MealError.order }
        try validate(record.active, through: record.end, now: now, excluding: record.id)
        records.removeAll { $0.id == record.id }
        records.append(record)
        if [7, 30].contains(records.count), milestoneSeen.insert(records.count).inserted {
            milestonePending = records.count
        }
    }

    static func day(_ date: Date, zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func trend(days: Int, now: Date, zone: TimeZone) -> [TrendPoint] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let grouped = Dictionary(grouping: records.filter { $0.active.bookID == selectedBook }) { record in
            Self.day(record.end, zone: TimeZone(identifier: record.endZone) ?? zone)
        }
        return (0..<days).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let key = Self.day(date, zone: zone)
            guard let items = grouped[key] else { return nil }
            return TrendPoint(day: key, seconds: items.map(\.duration).reduce(0, +) / Double(items.count))
        }
    }

    func csv() -> String {
        let format = ISO8601DateFormatter()
        let rows = bookRecords.map { record in
            [format.string(from: record.active.start), record.active.zone, format.string(from: record.end), record.endZone, String(Int(record.duration))].joined(separator: ",")
        }
        return (["started_at_utc,start_timezone,ended_at_utc,end_timezone,duration_seconds"] + rows).joined(separator: "\r\n") + "\r\n"
    }
}

struct TrendPoint: Equatable {
    let day: String
    let seconds: TimeInterval
}
