import Foundation

public enum SystemInfo {
    public static func macOSVersion() -> String {
        let result = Shell.run(MBConstants.swVersTool, ["-productVersion"], timeout: 5)
        let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.succeeded && !value.isEmpty ? value : "unknown"
    }

    public static func architecture() -> String {
        let result = Shell.run("/usr/bin/uname", ["-m"], timeout: 5)
        let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.succeeded ? value : "unknown"
    }

    public static func isRoot() -> Bool {
        geteuid() == 0
    }

    public static func isInteractiveTerminal() -> Bool {
        isatty(STDIN_FILENO) != 0
    }
}

/// 定位真实登录用户的环境（sudo / osascript / launchd 提权场景下不能直接用 getuid()）。
public enum UserEnvironment {
    private static func sudoUserPasswd() -> UnsafeMutablePointer<passwd>? {
        guard let sudoUser = ProcessInfo.processInfo.environment["SUDO_USER"],
              !sudoUser.isEmpty,
              sudoUser != "root" else { return nil }
        return getpwnam(sudoUser)
    }

    /// `/dev/console` 的属主是当前图形登录用户。GUI 通过 osascript 提权时没有 SUDO_USER，
    /// 只能靠它找出目标用户，否则会把 /var/root 当成用户目录。
    private static func consoleUserPasswd() -> UnsafeMutablePointer<passwd>? {
        var info = stat()
        guard stat("/dev/console", &info) == 0, info.st_uid != 0 else { return nil }
        return getpwuid(info.st_uid)
    }

    private static func targetPasswd() -> UnsafeMutablePointer<passwd>? {
        if let pw = sudoUserPasswd() { return pw }
        if geteuid() != 0 { return getpwuid(getuid()) }
        if let pw = consoleUserPasswd() { return pw }
        return getpwuid(0)
    }

    /// 目标用户的 uid（root 且无图形登录用户时为 0）。
    public static var uid: uid_t {
        return targetPasswd()?.pointee.pw_uid ?? getuid()
    }

    public static var homeDirectory: String {
        guard let pw = targetPasswd() else { return NSHomeDirectory() }
        return String(cString: pw.pointee.pw_dir)
    }

    public static var userName: String {
        guard let pw = targetPasswd() else { return NSUserName() }
        return String(cString: pw.pointee.pw_name)
    }
}

/// SwitchHosts 探测（与 Python 版 doctor 一致）。
public enum SwitchHostsDetector {
    public static func isPresent() -> Bool {
        let home = UserEnvironment.homeDirectory
        let supportDir = home + "/Library/Application Support/SwitchHosts"
        let appInfo = "/Applications/SwitchHosts.app/Contents/Info.plist"
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: supportDir, isDirectory: &isDir), isDir.boolValue {
            return true
        }
        return fm.fileExists(atPath: appInfo)
    }

    /// 读取 SwitchHosts 的 write_mode；读取失败返回 "unknown"。
    public static func writeMode() -> String {
        let path = UserEnvironment.homeDirectory + "/.SwitchHosts/config/dict/cfg.json"
        guard let data = FileManager.default.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mode = object["write_mode"] as? String else {
            return "unknown"
        }
        return mode
    }
}
