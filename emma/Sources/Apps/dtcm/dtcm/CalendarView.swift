import Foundation

/// The four views of the main window (dayglance.c, weekglance.c,
/// monthglance.c, yearglance.c).
enum CalendarView: String, CaseIterable {
    case day, week, month, year
    var label: String { rawValue.capitalized }
}
