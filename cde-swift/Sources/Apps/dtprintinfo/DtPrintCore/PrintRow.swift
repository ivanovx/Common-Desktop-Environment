import Foundation

/// One line of the window: a printer, one of its jobs, or the note that it
/// has none (DtWorkArea.C, DtPrinterIcon.C, DtPrtJobIcon.C).
public enum PrintRow: Equatable, Sendable {
    case printer(Printer, isOpen: Bool)
    case job(PrintJob)
    case empty(printer: String)
}
