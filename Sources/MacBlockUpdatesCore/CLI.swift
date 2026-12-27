import Foundation

/// 命令行入口：参数解析与命令分发。
public enum CLI {
    public static var usage: String {
        """
        mublock — macOS 系统更新屏蔽工具（Swift 版） v\(MBConstants.version)

        用法：
          mublock [命令] [参数]

        命令：
          block [天数]          屏蔽所有系统更新（默认延迟 \(MBConstants.defaultDelay) 天）[需要 root]
          major-only [天数]     只屏蔽大版本升级，保留次要/安全更新 [需要 root]
          apply [--delay N] [--no-hosts] [--watch]
                                应用屏蔽；--no-hosts 等价于 major-only；--watch 同时启用定期复查 [需要 root]
          badge                 只清除系统设置里的更新小红点 [需要 root]
          restore [--keep-hosts]
                                恢复系统更新；--keep-hosts 保留 hosts 屏蔽块 [需要 root]
          status                查看当前各层状态（只读）
          verify                验证屏蔽是否真的生效（只读）
          doctor                环境体检：提权能力、描述文件通道、SwitchHosts、解析器行为（只读）
          watch --install       启用每小时自动复查（异常自动修复）[需要 root]
          watch --uninstall     停用定期复查 [需要 root]
          watch --once          复查并修复一次（需要 root 才能修复）
          uninstall             彻底卸载（含恢复与停用复查）[需要 root]
          adobe [apply|status|remove|restore] [--url URL]
                                下载 Adobe 遥测屏蔽列表并写入 hosts 中缺失的域名
                                （默认地址可在 GUI 设置，未设置时用 https://macwk.cn/list.txt；
                                 --url 可临时指定地址；status 只读；remove 仅移除托管块；
                                 restore 恢复正常：解除 hosts 中全部 Adobe 域名的拦截）[需要 root]
          defaults              全部恢复默认：停用定期复查，只撤销 mublock 自身写入的 Apple 更新屏蔽
                                与 Adobe 托管块（其它应用的 hosts 修改保持不变）[需要 root]
          hosts reset           把 /etc/hosts 重置为 macOS 默认内容（移除所有工具写入的屏蔽条目，
                                写入前自动备份到 /var/db/mublock-hosts-backup）[需要 root]
          profile <generate|install|remove> [--delay N]
                                生成/安装/移除 .mobileconfig 描述文件（备用查看路径）
          menu                  交互式菜单（无参数且位于终端时默认进入）
          help                  显示本帮助

        当前系统：macOS \(SystemInfo.macOSVersion())
        """
    }

    private static func parseDays(_ text: String) -> Int? {
        guard let value = Int(text), value > 0, value <= 100_000 else { return nil }
        return value
    }

    private static func parseSingleDelay(_ rest: [String]) -> Int? {
        var delay = MBConstants.defaultDelay
        var index = 0
        while index < rest.count {
            let arg = rest[index]
            switch arg {
            case "--help", "-h":
                print(usage)
                exit(0)
            case "--delay":
                guard index + 1 < rest.count, let value = parseDays(rest[index + 1]) else {
                    Output.fail("--delay 需要一个正整数天数")
                    return nil
                }
                delay = value
                index += 2
            default:
                if arg.hasPrefix("-") {
                    Output.fail("未知参数：\(arg)")
                    return nil
                }
                guard let value = parseDays(arg) else {
                    Output.fail("天数必须为正整数：\(arg)")
                    return nil
                }
                delay = value
                index += 1
            }
        }
        return delay
    }

    private static func runApply(rest: [String], rawArgs: [String]) -> Int32 {
        var delay = MBConstants.defaultDelay
        var noHosts = false
        var watch = false
        var index = 0
        while index < rest.count {
            let arg = rest[index]
            switch arg {
            case "--help", "-h":
                print(usage)
                return 0
            case "--no-hosts":
                noHosts = true
                index += 1
            case "--watch":
                watch = true
                index += 1
            case "--delay":
                guard index + 1 < rest.count, let value = parseDays(rest[index + 1]) else {
                    Output.fail("--delay 需要一个正整数天数")
                    return 2
                }
                delay = value
                index += 2
            default:
                Output.fail("未知参数：\(arg)")
                return 2
            }
        }

        if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
            return code
        }

        let code = noHosts ? Commands.majorOnly(delay: delay) : Commands.block(delay: delay)
        if watch {
            Output.say("")
            _ = WatchManager.install()
        }
        return code
    }

    private static func runWatch(rest: [String], rawArgs: [String]) -> Int32 {
        let sub = rest.first ?? "--install"
        switch sub {
        case "--once":
            return WatchManager.runOnce()
        case "--install":
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
            return WatchManager.install() ? 0 : 1
        case "--uninstall":
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
            WatchManager.uninstall()
            return 0
        default:
            Output.fail("未知参数：\(sub)（可用：--install / --uninstall / --once）")
            return 2
        }
    }

    private static func runAdobe(rest: [String], rawArgs: [String]) -> Int32 {
        var action = "apply"
        var explicitURL: String?
        var index = 0
        while index < rest.count {
            let arg = rest[index]
            switch arg {
            case "--help", "-h":
                print(usage)
                return 0
            case "--url":
                guard index + 1 < rest.count, !rest[index + 1].isEmpty else {
                    Output.fail("--url 需要一个列表地址")
                    return 2
                }
                explicitURL = rest[index + 1]
                index += 2
            case "apply", "update":
                action = "apply"
                index += 1
            case "status":
                action = "status"
                index += 1
            case "remove", "clear":
                action = "remove"
                index += 1
            case "restore", "reset", "normal":
                action = "restore"
                index += 1
            default:
                Output.fail("未知参数：\(arg)（可用：apply / status / remove / restore / --url URL）")
                return 2
            }
        }

        // 未显式指定 --url 时，使用应用设置（GUI 中保存的 Adobe 清单地址），缺省为默认地址。
        let url = explicitURL ?? SettingsStore.load().adobeListURL

        switch action {
        case "status":
            return Commands.adobeStatus()
        case "remove":
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
            return Commands.adobeRemove()
        case "restore":
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
            return Commands.adobeRestore(url: url)
        default:
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
            return Commands.adobeApply(url: url)
        }
    }

    private static func runDefaults(rest: [String], rawArgs: [String]) -> Int32 {
        for arg in rest {
            if arg == "--help" || arg == "-h" {
                print(usage)
                return 0
            }
            Output.fail("未知参数：\(arg)")
            return 2
        }
        if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
            return code
        }
        return Commands.resetAllDefaults()
    }

    private static func runHosts(rest: [String], rawArgs: [String]) -> Int32 {
        let sub = rest.first ?? "reset"
        switch sub {
        case "--help", "-h", "help":
            print(usage)
            return 0
        case "reset", "restore", "default":
            if rest.count > 1 {
                Output.fail("未知参数：\(rest[1])")
                return 2
            }
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
            return Commands.hostsReset()
        default:
            Output.fail("未知参数：\(sub)（可用：hosts reset）")
            return 2
        }
    }

    private static func runProfile(rest: [String], rawArgs: [String]) -> Int32 {
        guard let action = rest.first else {
            Output.fail("用法：mublock profile <generate|install|remove> [--delay N]")
            return 2
        }
        var delay = MBConstants.defaultDelay
        var index = 1
        while index < rest.count {
            let arg = rest[index]
            if arg == "--delay" {
                guard index + 1 < rest.count, let value = parseDays(rest[index + 1]) else {
                    Output.fail("--delay 需要一个正整数天数")
                    return 2
                }
                delay = value
                index += 2
            } else if arg == "--help" || arg == "-h" {
                print(usage)
                return 0
            } else {
                Output.fail("未知参数：\(arg)")
                return 2
            }
        }

        guard ["generate", "install", "remove"].contains(action) else {
            Output.fail("未知的 profile 动作：\(action)（可用：generate / install / remove）")
            return 2
        }

        if action == "remove" {
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: rawArgs) {
                return code
            }
        }
        return Commands.profile(action: action, delay: delay)
    }

    public static func run(_ argv: [String]) -> Int32 {
        let args = Array(argv.dropFirst())
        guard let command = args.first else {
            if SystemInfo.isInteractiveTerminal() {
                return Commands.menu()
            }
            print(usage)
            return 0
        }
        let rest = Array(args.dropFirst())

        switch command {
        case "help", "-h", "--help":
            print(usage)
            return 0

        case "--version", "-v", "version":
            Output.say("mublock (Swift) v\(MBConstants.version)")
            return 0

        case "status":
            return Commands.status()

        case "verify":
            return Commands.verify()

        case "doctor":
            return Commands.doctor()

        case "menu":
            guard SystemInfo.isInteractiveTerminal() else {
                Output.fail("menu 需要在交互式终端中运行")
                return 1
            }
            return Commands.menu()

        case "block":
            guard let delay = parseSingleDelay(rest) else { return 2 }
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: args) { return code }
            return Commands.block(delay: delay)

        case "major-only", "majoronly":
            guard let delay = parseSingleDelay(rest) else { return 2 }
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: args) { return code }
            return Commands.majorOnly(delay: delay)

        case "apply":
            return runApply(rest: rest, rawArgs: args)

        case "badge":
            for arg in rest {
                guard ["--followup-only", "--skip-followup", "--help", "-h"].contains(arg) else {
                    Output.fail("未知参数：\(arg)")
                    return 2
                }
            }
            if rest.contains("--help") || rest.contains("-h") {
                print(usage)
                return 0
            }
            if rest.contains("--followup-only") {
                return Commands.badgeFollowUpOnly()
            }
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: args) { return code }
            return Commands.badge(skipFollowUp: rest.contains("--skip-followup"))

        case "restore":
            var keepHosts = false
            for arg in rest {
                switch arg {
                case "--keep-hosts":
                    keepHosts = true
                case "--help", "-h":
                    print(usage)
                    return 0
                default:
                    Output.fail("未知参数：\(arg)")
                    return 2
                }
            }
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: args) { return code }
            return Commands.restore(keepHosts: keepHosts)

        case "watch":
            return runWatch(rest: rest, rawArgs: args)

        case "uninstall":
            if let code = Privilege.escalateIfNeeded(requiresRoot: true, rawArgs: args) { return code }
            return Commands.uninstall()

        case "profile":
            return runProfile(rest: rest, rawArgs: args)

        case "adobe":
            return runAdobe(rest: rest, rawArgs: args)

        case "defaults", "reset-all":
            return runDefaults(rest: rest, rawArgs: args)

        case "hosts":
            return runHosts(rest: rest, rawArgs: args)

        default:
            Output.fail("未知命令：\(command)")
            Output.say("")
            print(usage)
            return 2
        }
    }
}
