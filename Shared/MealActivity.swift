import ActivityKit
import Foundation

struct MealActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable { var start: Date; var zone: String }
    var intervalID: UUID
}

enum ExtraWidget: String, Codable, Hashable, Sendable {
    case home, lock, live
    static let group = "group.com.hgsldswk.mealgap"
    static let snapshotKey = "widgetSnapshot"
    static let scheme = "meal-gap"

    var url: URL? { URL(string: "\(Self.scheme)://widget/\(rawValue)") }
}

struct MealWidgetSnapshot: Codable, Equatable {
    var start: Date?
    var targetMinutes: Int?
    var fullAccess = false
    var expires: Date?
    var previews: Set<ExtraWidget> = []

    func allows(_ widget: ExtraWidget, at date: Date) -> Bool {
        if previews.contains(widget), let start, start <= date, date < start.addingTimeInterval(8 * 3600) { return true }
        return fullAccess && (expires.map { date < $0 } ?? true)
    }
}
