/// Защо чакането е прекъснато.
enum Interruption: Error, Equatable {
    /// Екранът е излязъл или е пратил нещо невалидно.
    case closed
    /// SIGTERM: демонът спира дисплея.
    case terminated
    /// SIGHUP: нови настройки.
    case hangup
    /// Отдалеченият X сървър не отговаря.
    case displayLost
}
