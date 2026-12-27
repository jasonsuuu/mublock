import Foundation

/// 终端输出助手。非 TTY（管道、日志）时自动去掉 ANSI 颜色。
public enum Output {
    private static var colorEnabled: Bool {
        isatty(STDOUT_FILENO) != 0
    }

    private static let red = "\u{1B}[31m"
    private static let green = "\u{1B}[32m"
    private static let yellow = "\u{1B}[33m"
    private static let blue = "\u{1B}[34m"
    private static let dimCode = "\u{1B}[2m"
    private static let reset = "\u{1B}[0m"

    private static func paint(_ code: String, _ text: String) -> String {
        colorEnabled ? "\(code)\(text)\(reset)" : text
    }

    private static func writeLine(_ line: String, toStderr: Bool = false) {
        let data = Data((line + "\n").utf8)
        if toStderr {
            FileHandle.standardError.write(data)
        } else {
            FileHandle.standardOutput.write(data)
        }
    }

    public static func say(_ text: String = "") {
        writeLine(text)
    }

    public static func info(_ text: String) {
        writeLine(text)
    }

    public static func ok(_ text: String) {
        writeLine("\(paint(green, "[ok]")) \(text)")
    }

    public static func warn(_ text: String) {
        writeLine("\(paint(yellow, "[warn]")) \(text)", toStderr: true)
    }

    public static func fail(_ text: String) {
        writeLine("\(paint(red, "[fail]")) \(text)", toStderr: true)
    }

    public static func step(_ text: String) {
        writeLine("\(paint(blue, "==>")) \(text)")
    }

    public static func dim(_ text: String) {
        writeLine(paint(dimCode, text))
    }
}
