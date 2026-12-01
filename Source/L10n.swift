import Foundation

// MARK: - 本地化辅助
// 提供 L() 简写，并支持带格式参数的本地化
func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, comment: "")
    if args.isEmpty {
        return format
    }
    return String(format: format, locale: Locale.current, arguments: args)
}
