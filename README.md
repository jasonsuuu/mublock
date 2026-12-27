# MacBlockUpdates（Swift 版）

`mublock` 的 Swift 原生实现，基于 [dennischancs/mac-block-updates](https://github.com/dennischancs/mac-block-updates)（Shell 版 `update-blocker.sh` 与 Python 版 `mublock`）移植而来。

目标不变：**让 Mac 停在当前 macOS 大版本，不再被大版本升级反复骚扰**；同时把三层屏蔽机制（托管偏好、hosts、系统域偏好）、状态判定、定期复查、`.mobileconfig` 生成等全部能力用 Swift 重新实现，不依赖 bash / Python / awk。

- 命令行 `mublock` + **SwiftUI 图形界面 `Mublock.app`**（Apple 浅色简约风界面，全站 token 化；品牌橙 `#E67014` 只作点缀，macOS 26 上卡片走原生 Liquid Glass，macOS 14–15 上为白底圆角卡片）
- 与原版共用同一套路径、plist 键名与 `state` 文件格式，两个版本可以混用、互相恢复
- 纯逻辑（hosts 过滤、托管偏好解析、状态判定、输出解析、状态存储、描述文件生成、Adobe 列表处理）有 87 项单元测试覆盖（Swift Testing 76 + XCTest 11）

---

## 构建与使用

要求：macOS 14+；编译需要 Xcode 26+（或带 macOS 26 SDK 的 Swift 6.2+ 工具链，GUI 的 Liquid Glass 分支需要 macOS 26 SDK）。测试同时使用 Swift Testing 与 XCTest，需要完整 Xcode。

```bash
# 调试构建（CLI）
swift build

# 发布构建（CLI）
swift build -c release

# 运行（可直接用 .build/release/mublock，也可复制到 PATH 中）
.build/release/mublock status
sudo .build/release/mublock apply --no-hosts

# 构建 GUI 应用包 → build/Mublock.app（内含 Helpers/mublock）
./scripts/build-app.sh            # 默认 release；传 debug 可构建调试版
open build/Mublock.app

# 运行测试（Swift Testing 76 项 + XCTest 11 项）
swift test
# 若在沙箱环境里 SwiftPM 自身沙箱不可用，可加 --disable-sandbox
```

> 建议先跑只读的 `mublock doctor` 和 `mublock status`，确认环境与当前状态。

---

## GUI 应用（SwiftUI）

`./scripts/build-app.sh` 会同时编译 `mublock` 与 `MublockApp`，并组装成 `build/Mublock.app`（ad-hoc 签名，`Contents/Helpers/mublock` 为内置 CLI）。

- **界面**：Apple 浅色简约风，遵循 `DESIGN.md` 的原生优先、克制、一致原则 —— 所有间距 / 圆角 / 字重 / 颜色来自 `AppTheme` 单一 token 源（`@Environment(\.appTheme)` 注入），组件走 `AppControls` 薄封装。系统窗口底 + 中性卡片 + 1px 发丝边，卡片 hover 才淡入轻投影；品牌橙 `#E67014` 只用在图标、状态圆点、选中态与唯一主按钮，其余操作统一浅底细描边或纯文字；标签文字用高对比 `.primary`，状态色只给圆点与描边。左侧为主状态卡（状态圆标、屏蔽是否生效、当前策略、延迟天数、小红点、定期复查、刷新时间），右侧为保护策略（四个视觉重量拉平的浅底操作瓦片 + 延迟 1/3/10 年分段控件）、防护层状态（托管偏好 / hosts / 定期复查）、**Adobe 遥测屏蔽**（覆盖统计 + 应用/更新与移除）、系统域偏好五行开关状态、操作日志。
- **外观分层**：
  - macOS 26+：卡片使用 SwiftUI 原生 `.glassEffect`（`Glass.regular`），外层用 `GlassEffectContainer` 归组；菜单里可勾选「对照调试：普通卡片」切回白底卡片（同时跳过 Glass 分组）。
  - macOS 14–15：自动使用中性卡片 + 发丝边 + hover 轻投影（`CardSurfaceModifier`）。
- **强制浅色**：窗口外观固定为 Aqua，深色系统下也保持浅色简约风格。
- **操作方式**：所有修改系统设置的按钮都会调用内置 `mublock` 命令行，并通过 `osascript ... with administrator privileges` 弹出系统管理员密码框；命令输出（`[ok]` / `[warn]` / `[fail]` / `==>`）按级别以彩色圆点标记后写入「操作日志」。只读操作（验证效果、诊断）直接执行。
- **右上角入口**：
  - **hosts 清单**：只读弹层预览 `/etc/hosts`（行号、注释弱化、mublock 块标记高亮、总行数 / 更新屏蔽块 / Adobe 托管与拦截统计），可重新加载、「在文本编辑中打开」、在访达中显示，或点 **「hosts 恢复默认」**（带确认）：把 `/etc/hosts` 重置为 macOS 默认内容（仅 localhost / broadcasthost / ::1），移除所有工具与手工写入的屏蔽条目（不区分写入者，包括 MacDomainBlock、mublock、SwitchHosts 等），写入前自动备份原文件到 `/var/db/mublock-hosts-backup` 并刷新 DNS。
  - **Adobe 清单地址**：查看并修改下载 Adobe 遥测列表的 HTTP(S) 地址（默认 `https://macwk.cn/list.txt`）；「保存」写入 `~/Library/Application Support/mublock/settings.json` 后，「应用 / 更新」与「恢复正常」都会带 `--url` 使用该地址；「全部恢复默认」带确认，且**只撤销 mublock 自己写入的修改**：停用定期复查、解除托管偏好与系统更新设置、移除 mublock 的 hosts 更新屏蔽块与 Adobe 托管块，并重置 Adobe 清单地址、延迟档位（10 年 / 3650 天）与「对照调试：普通卡片」开关；其它应用（如 MacDomainBlock）写入 hosts 的条目保持不变。要连同其它应用的条目一起清掉、把 hosts 彻底恢复默认，用「hosts 清单」里的「hosts 恢复默认」。
- **可用操作**：只屏蔽大版本、全部屏蔽更新、清除更新小红点、恢复系统更新（带确认）、应用 / 更新 Adobe 屏蔽规则（从当前配置的清单地址下载并补齐 hosts 缺失域名）、恢复正常（解除 hosts 中全部 Adobe 域名拦截，含其它工具写入的条目，带确认）、移除 mublock 写入的 Adobe 托管块、验证效果、刷新、菜单里的诊断 / 启用或停用定期复查。
- **开发自检**：
  - `MUBLOCK_SELFTEST=1 build/Mublock.app/Contents/MacOS/Mublock` 打印解析到的内置 CLI 路径后退出
  - `MUBLOCK_RENDER_SNAPSHOT=/tmp/ui.png build/Mublock.app/Contents/MacOS/Mublock` 离屏渲染一份界面 PNG 后退出（`ImageRenderer` 不渲染可滚动内容与原生控件，仅供布局检查；外观以真实运行为准）；`MUBLOCK_RENDER_PANEL=hosts|adobe` 可同时渲染对应弹层；`MUBLOCK_RENDER_FLAT=1` 展开滚动容器与 Menu 占位（配合 `MUBLOCK_RENDER_HEIGHT` 查看完整右侧面板）
  - `MUBLOCK_OPEN_PANEL=hosts|adobe build/Mublock.app/Contents/MacOS/Mublock` 启动时直接打开对应弹层，便于真实截屏核对

### 应用图标

- 设计：白底黑线极简 —— 纯白连续圆角底板（仅留极淡灰边与轻投影），粗黑圆头线条勾出盾牌轮廓，内含两条圆头暂停竖线，寓意「阻断系统更新」；按 macOS 圆角网格（824×824 主体、连续圆角 185.4、1024 画布）绘制，含 16–1024 全套尺寸。
- 源文件：`scripts/icon/main.swift`（SwiftUI `ImageRenderer` 离屏渲染，可改参数后重新生成）
- 产物：`Resources/AppIcon-1024.png`、`Resources/AppIcon.icns`（打包时自动放入 `Mublock.app/Contents/Resources/` 并写入 `CFBundleIconFile`）
- 重新生成：`./scripts/make-icon.sh`

---

## 命令

| 命令 | 作用 | 需要 root |
|---|---|---|
| `mublock`（无参数，终端中） | 打开交互式菜单 | 视所选操作 |
| `block [天数]` | 屏蔽所有系统更新（默认延迟 3650 天） | 是 |
| `major-only [天数]` | 只屏蔽大版本升级，保留次要/安全更新 | 是 |
| `apply [--delay N] [--no-hosts] [--watch]` | 应用屏蔽；`--no-hosts` 等价于 `major-only`；`--watch` 同时启用定期复查 | 是 |
| `badge` | 只清除系统设置里的更新小红点：清 `AttentionPrefBundleIDs` 更新角标（容器 + 主目录两份偏好）、删 FollowUp 里的软件更新条目、清更新缓存并重启 Dock / followupd；不写 hosts 拦截。内部参数 `--skip-followup`（root 步骤跳过 TCC 受限的 FollowUp 库）与 `--followup-only`（以当前用户身份清理 FollowUp 库，供 GUI 两步流程调用） | 是（`--followup-only` 否） |
| `restore [--keep-hosts]` | 恢复系统更新（只移除 mublock 自己写入的 hosts 屏蔽块，其它应用的条目保持不变）；`--keep-hosts` 保留 hosts 屏蔽块 | 是 |
| `defaults` | 全部恢复默认（仅撤销 mublock 自身）：停用定期复查、解除 mublock 的 Apple 更新屏蔽与 Adobe 托管块；其它应用的 hosts 修改保持不变 | 是 |
| `hosts reset` | hosts 恢复默认：把 `/etc/hosts` 重置为 macOS 默认内容，移除所有工具与手工写入的屏蔽条目，写入前自动备份 | 是 |
| `status` | 查看各层状态与实际效果（只读） | 否 |
| `verify` | 实测验证屏蔽是否真的生效（只读） | 否 |
| `doctor` | 环境体检：提权能力、描述文件通道、SwitchHosts、解析器行为（只读） | 否 |
| `watch --install` | 启用每小时自动复查（异常自动修复） | 是 |
| `watch --uninstall` | 停用定期复查 | 是 |
| `watch --once` | 复查并修复一次（修复需要 root） | 修复时 |
| `adobe [apply\|status\|remove\|restore] [--url URL]` | 下载 Adobe 遥测屏蔽列表（默认取应用设置中的地址，未设置时为 `https://macwk.cn/list.txt`；`--url` 可临时覆盖），把 hosts 中缺失的域名以 `0.0.0.0` 写入托管块；`status` 只读查看当前清单地址、托管条数与覆盖情况；`remove` 仅移除 mublock 写入的托管块；`restore` 恢复正常：解除 hosts 中全部 Adobe 域名拦截（不区分写入者，不影响其它域名与 macOS 更新屏蔽） | apply / remove / restore 是 |
| `uninstall` | 彻底卸载（恢复 + 停用复查 + 清理 Adobe 托管块 / 缓存 + 清理文件） | 是 |
| `profile generate\|install\|remove [--delay N]` | 生成/安装/移除 `.mobileconfig`（备用查看路径） | remove 需要 |
| `help` / `--help` | 帮助 | 否 |

### Adobe 遥测屏蔽（合并自 Adobe IP's block fixer）

来源脚本的职责是下载 `https://macwk.cn/list.txt`（MacWk 维护的 Adobe 遥测域名列表），把 `/etc/hosts` 里还没有的域名追加为 `0.0.0.0 <domain>`。Swift 版合并后的行为：

- 解析：跳过空行与注释行，支持 `0.0.0.0 domain`、`127.0.0.1 domain`、裸域名及行内注释；去重、小写、过滤非法 token（如带端口的 `x:80`）
- 写入：只把 hosts 中**尚不存在**的域名（按字段比对，`0.0.0.0` / `::` / 其它 IP 行都算已覆盖）追加进独立托管块 `# >>> mublock adobe block >>>` … `# <<< mublock adobe block <<<`；存在 SwitchHosts 标记时插到标记之前；已在 hosts 中的条目不会重复写入，因此不会与 MacDomainBlock 等其它工具冲突
- 更新：重复执行会按最新列表刷新托管块（移除列表里已不存在的旧项、补齐新增项）；列表无变化时不改动 hosts
- 移除：`mublock adobe remove`（或 GUI 的「移除」）只删除 mublock 自己写入的托管块，其它工具或手工维护的 Adobe 条目原样保留
- 恢复正常：`mublock adobe restore`（或 GUI 的「恢复正常」，带确认）解除 hosts 中**所有** Adobe 域名的拦截，不区分写入者：整块移除 mublock 托管块；其它工具屏蔽块（`# >>> …` / `# <<< …`）与手工条目里指向 `0.0.0.0` / `::` / `127.0.0.1` 等拦截地址的 Adobe 域名一并移除；同一行还映射其它域名时只裁剪 Adobe 域名、保留其它域名与行内注释；被清空的其它工具屏蔽块（连同起止标记）一并清理；非 Adobe 域名与 macOS 更新屏蔽块不受影响。域名依据优先用在线列表，下载失败自动退回本地缓存；无缓存时至少清理 mublock 托管块
- 状态：下载成功后把域名列表缓存在 `/var/db/mublock-adobe/domains.txt`（0644），`mublock adobe status`、`mublock status` 与 GUI 可离线显示已有条目对列表的覆盖率
- 清单地址设置：GUI 右上角「Adobe 清单地址」保存到 `~/Library/Application Support/mublock/settings.json`（`{"adobeListURL": "…"}`，仅接受 http/https，非法/损坏时回退默认）；CLI 未传 `--url` 时也会读取该设置
- 全部恢复默认：`mublock defaults`（GUI 的「全部恢复默认」，带确认）先停用定期复查，再执行 `restore`（只移除 mublock 自己的 hosts 更新屏蔽块）与 `adobe remove`（只移除 mublock 的 Adobe 托管块），最后 GUI 侧重置应用设置（清单地址、延迟档位、调试开关）；其它应用的 hosts 条目一律不动
- hosts 恢复默认：`mublock hosts reset`（GUI 的「hosts 清单 → hosts 恢复默认」，带确认）把 `/etc/hosts` 重置为 macOS 默认内容（仅 localhost / broadcasthost / ::1），不区分写入者移除所有屏蔽条目，写入前自动备份到 `/var/db/mublock-hosts-backup/hosts-YYYYMMDD-HHmmss.bak`，并刷新 DNS
- 不影响更新屏蔽：Adobe 托管块与 macOS 更新屏蔽块互相独立；`restore` 不清理 Adobe 块（`uninstall` 会清理）；`restore` 与 `defaults` 都不触碰其它应用写入的条目（如 MacDomainBlock 的 `sysupd` 块），需要清理时用 `hosts reset`

```bash
# 应用 / 更新 Adobe 屏蔽（需要管理员权限）
sudo mublock adobe
# 只读查看托管条数与列表覆盖
mublock adobe status
# 移除 mublock 写入的 Adobe 托管块
sudo mublock adobe remove
# 恢复正常：解除所有 Adobe 域名拦截（不区分写入者）
sudo mublock adobe restore
# 自定义列表地址
# 临时指定列表地址（不改应用设置）
sudo mublock adobe --url https://example.com/list.txt
```

### 推荐配置

- **只挡大版本、次要/安全更新照收**：`sudo mublock major-only`（或 `apply --no-hosts`）
- **想同时拦网络层（连安全更新也收不到）**：`sudo mublock block`（或 `apply`）
- **恢复**：`sudo mublock restore`

### 提权方式

以非 root 运行需要特权的命令时，程序会自动以 root 重跑自身：

1. 有缓存的 sudo 凭据 → 直接无感执行
2. 交互式终端 → `sudo` 在终端里提示密码
3. 非交互环境（CI、脚本、应用内调用）→ 通过 `osascript` 弹出系统管理员密码框（180 秒超时）

---

## 三层屏蔽机制（与原版一致）

| 层 | 挡什么 | 机制 |
|---|---|---|
| 托管偏好（核心） | 大版本升级 + 小红点 | `/Library/Managed Preferences/com.apple.SoftwareUpdate.plist`（`forceDelayedMajorSoftwareUpdates=true`、`MajorOSManagedDeferredInstallDelay=3650`）、`com.apple.applicationaccess.plist`、`com.apple.SetupAssistant.managed.plist`（`SkipSetupItems`） |
| 系统域偏好 | 自动检查/下载/安装 | `/Library/Preferences/com.apple.SoftwareUpdate` 的 5 个开关 |
| hosts | 更新服务器网络访问 | 9 个更新域名指向 `127.0.0.1`，屏蔽块放在 SwitchHosts 标记**之前** |

> 小红点（macOS 14+）实际由 `~/Library/Preferences/com.apple.systempreferences.plist`（及容器内副本）的 `AttentionPrefBundleIDs` 渲染，源头是 `~/Library/CoreFollowUp/items.db` 里的软件更新 FollowUp 条目。`badge` 按此清理并重启 Dock；`status` / `verify` / `watch` 与 GUI 都以「是否存在激活的更新角标」判定小红点状态。`~/Library/CoreFollowUp` 受 TCC 保护，需在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」勾选 Mublock 后，GUI 的「清除更新小红点」才能删掉侧栏条目（GUI 会先以管理员权限清角标，再由 Mublock 自身执行 `badge --followup-only`；未授权时提示并自动打开该设置面板）。

几个已经固化在实现里的实测结论：

- 系统真正读取的是**托管偏好文件**，不是描述文件本体；不需要安装 `.mobileconfig`、不需要 GUI 确认。
- 延迟天数 3650 天系统照单全收，90 天不是硬上限。
- 恢复时必须**显式写入关闭值**（`forceDelayedMajorSoftwareUpdates=false`）并重启 `cfprefsd` / `softwareupdated`，只删文件不够。
- SwitchHosts（`write_mode=append`）重写 `/etc/hosts` 时只保留 `# --- SWITCHHOSTS_CONTENT_START ---` 之前的内容，所以屏蔽块必须插在标记之前。
- 写完 hosts 必须刷新解析器（`dscacheutil -flushcache` + `mDNSResponder`），并用 `getaddrinfo` 实测 `swscan.apple.com` 是否解析到回环地址。
- 判定不会产生假阳性：延迟层没开时，即使 hosts 把目录拦死也判定为 `inactive`；延迟层开启且目录被 hosts 拦住判定为 `degraded`（不是故障）。

---

## Swift 版的实现要点

### 模块划分

```
Sources/
├── mublock/main.swift                  # CLI 可执行入口（仅调用 CLI.run）
├── MublockApp/                         # SwiftUI GUI 目标（MublockApp）
│   ├── MublockApp.swift                # @main App 入口、窗口配置
│   ├── AppModel.swift                  # @Observable 状态模型、动作定义、输出解析
│   ├── CLIExecutor.swift               # 定位内置 mublock、osascript 提权执行、输出回收
│   ├── AppTheme.swift                  # 视觉 token 单一来源（刻度 / 颜色 / 字号 / 阴影 / 窗口配置）与环境注入
│   ├── AppControls.swift               # 共享组件：卡片 / 面板 / 标签 / 按钮 / 分段控件 / 弹层表面
│   ├── ContentView.swift               # 主窗口：状态卡、策略、防护层、Adobe、系统偏好、日志、弹层
│   └── SnapshotRenderer.swift          # 离屏渲染自检（MUBLOCK_RENDER_SNAPSHOT）
└── MacBlockUpdatesCore/
    ├── Constants.swift                 # 所有路径、键名、域名、标记
    ├── Output.swift                    # 终端着色输出
    ├── Shell.swift                     # 子进程执行（并发读管道 + 超时）与原子文件写入
    ├── Privilege.swift                 # sudo / osascript 提权
    ├── SystemInfo.swift                # 系统版本、原始用户环境、SwitchHosts 探测
    ├── HostsManager.swift              # hosts 过滤逻辑（awk 版的逐行等价 Swift 实现）
    ├── AdobeBlocklist.swift            # Adobe 遥测列表解析、托管块合并/移除、恢复正常（全量解除拦截）、覆盖/拦截统计、下载与缓存
    ├── SettingsStore.swift             # 应用设置（Adobe 清单地址）读写、校验与恢复默认
    ├── ManagedPrefs.swift              # 托管偏好 plist 的构造、解析、读写
    ├── SystemDomainPrefs.swift         # 系统域偏好（defaults）
    ├── StateStore.swift                # key=value 状态文件（与 Shell 版兼容）
    ├── Resolver.swift                  # getaddrinfo 实测 + 解析器刷新
    ├── SoftwareUpdate.swift            # softwareupdate --list 探测与输出解析
    ├── StatusEvaluator.swift           # effective / degraded / inactive 判定
    ├── ProfileGenerator.swift          # .mobileconfig 生成
    ├── WatchManager.swift              # launchd 定期复查（LaunchDaemon）
    ├── Commands.swift                  # 全部子命令与交互菜单
    └── CLI.swift                       # 参数解析与分发
Tests/MacBlockUpdatesCoreTests/         # Swift Testing 单元测试 + XCTest 兼容性测试
scripts/build-app.sh                    # 组装 build/Mublock.app
scripts/make-icon.sh                    # 渲染应用图标 → Resources/AppIcon.icns
scripts/icon/main.swift                 # 图标绘制源文件（SwiftUI ImageRenderer）
Resources/AppIcon-1024.png / AppIcon.icns  # 图标源图与打包产物
```

### 与原版的差异与改进

- **实现语言**：用 Swift 原生重写；hosts 过滤不再依赖 awk，plist 读写使用 `PropertyListSerialization`，DNS 实测使用 `getaddrinfo`，`softwareupdate --list` 使用带超时的 `Process` 封装。
- **定期复查更准确**：`state` 文件额外记录 `mode`（`block` / `major-only` / `badge`）与 `delay`。复查时按记录的模式只修复该模式应有的层——不会像旧版 watch 那样把 `major-only` 用户的 hosts 屏蔽重新加回去。旧 `state` 文件没有 `mode` 时默认按 `block` 处理，保持兼容。
- **小红点判定基于真实角标**：不再只看 `SkipSetupItems` 是否写入，而是同时检查 `AttentionPrefBundleIDs` 里是否还有激活的更新/FollowUp 角标；`watch --once` 在 badge / major-only / block 模式下都会执行同一套清理（清角标 + 尽量删 FollowUp 更新条目 + 清缓存 + 重启 Dock）。
- **提权定位登录用户**：`osascript` 提权场景没有 `SUDO_USER`，改为按 `/dev/console` 属主定位图形登录用户（sudo 仍优先 `SUDO_USER`），避免把 `/var/root` 当成用户目录、以错误用户身份改偏好。
- **复查无需额外脚本**：`watch --install` 把当前可执行文件复制到 `/usr/local/libexec/mac-block-updates-watch`，由 LaunchDaemon 以 root 调用 `watch --once`，修复时无需再次提权。
- **`major-only` 会清理遗留 hosts 块**：若之前跑过 `block`，再跑 `major-only` 会移除 hosts 屏蔽块并刷新解析器，确保安全更新通道恢复（`apply --no-hosts` 同理）。
- **状态文件兼容**：继续使用 `/var/db/mac-block-updates/state` 与 `key=value` 格式；`restore` 只还原记录过的开关，未记录的不去乱删。
- **交互菜单**：无参数且位于终端时进入纯 Swift 的终端编号菜单（不再依赖 `osascript choose from list`）。
- **SwiftUI GUI**：新增 `MublockApp` 目标与 `.app` 打包脚本；状态直接由 `MacBlockUpdatesCore` 读取判定，系统操作复用内置 CLI，行为与命令行 100% 一致；界面采用 Apple 浅色简约风（遵循 `DESIGN.md` 的 token 体系，品牌橙点缀、中性卡片、高对比标签），macOS 26 上卡片走原生 Liquid Glass，低版本走中性卡片；附带白底黑线简约风应用图标（盾牌 + 暂停竖线）。
- **原版兼容性**：保留原版所有命令别名（`majoronly`、`apply --no-hosts`、`apply --watch`、`restore --keep-hosts`、`profile ...`），并补上 `uninstall` 对旧 Python LaunchAgent 的清理。
- **合并 Adobe IP 屏蔽脚本**：新增 `adobe` 命令与 GUI「Adobe 遥测屏蔽」面板；用托管块替代裸追加，支持幂等刷新、只移除自己的条目、SwitchHosts 标记前插入、列表缓存与覆盖率统计；已存在于 hosts 的域名（例如 MacDomainBlock 写入的条目）自动跳过，不会重复写入；新增「恢复正常」模式（`adobe restore`）可一次解除全部 Adobe 域名拦截（含 MacDomainBlock 等其它工具写入的条目与空块标记），不影响其它域名与 macOS 更新屏蔽。

### 已知限制

- 提权时 `osascript` 非交互密码框超时 180 秒；无人确认时会失败并返回非 0。
- `status` 为了速度不执行 `softwareupdate --list`（与 Shell 版一致），实际更新列表由 `verify` 探测（最多等 20 秒）。
- 与原版一样，挡的是「当前这个大版本」：Apple 发布新的大版本后，延迟会从新版本发布日重新计算，建议开启 `watch` 定期复查。
- `~/Library/CoreFollowUp` 受系统隐私保护（TCC）：未授予「完全磁盘访问权限」时无法删除 FollowUp 数据库里的更新条目（系统设置侧栏会继续显示「有软件更新可用 1」），`badge` 会降级为「仍清掉角标并给出授权提示」，不视为失败。给 Mublock 授权后重新点「清除更新小红点」即可；若该面板里没有 Mublock，点「+」选择 `/Applications/Mublock.app`。
- block 模式下 hosts 把 `swscan.apple.com` 等更新域名指向 `127.0.0.1`，打开「系统设置 → 软件更新」看到「无法检查更新 不能连接到软件更新服务器」属于屏蔽生效的预期现象，不是故障。
- 小红点的最终显示由 Dock 决定；`badge` 清理后会重启 Dock 立即刷新，若刚执行完仍显示，退出并重开「系统设置」即可。
- Adobe 屏蔽只管理 mublock 自己的托管块：如果 hosts 中已由 MacDomainBlock 等工具写入全部列表域名，`adobe` 不会重复追加；此时「移除」（`adobe remove`）只清理 mublock 托管块，不会删除其它工具的条目；要连其它工具的 Adobe 条目一并清理、让 Adobe 恢复正常联网，用「恢复正常」（`adobe restore`）。

---

## 测试

```bash
swift test
```

当前 **94 项测试**（Swift Testing 83 项 + XCTest 11 项，均通过），覆盖：

- hosts 渲染：标记前插入、末尾追加、幂等、旧块/裸条目/注释迁移清理、不误伤其它条目、移除无残留、模拟 SwitchHosts 重写后存活、错误位置的反证、精确输出对齐
- 托管偏好：三份 plist 的结构与 `plutil -lint` 校验、延迟解析、中性值、`SkipSetupItems` 解析
- 小红点清理（`BadgeCleaner`）：更新角标键匹配与 `AttentionPrefBundleIDs` 解析、`defaults` 参数构造、FollowUp 匹配 SQL 构造与顺序、真实 `defaults` 清理（保留其它角标键 / 仅剩更新条目时整键删除）、临时 sqlite 库只删软件更新条目（含 notifications / actions）
- 状态判定：`effective` / `degraded` / `inactive` 及反假阳性
- `softwareupdate --list` 输出解析（无更新 / 有更新 / 网络失败 / 超时）
- 状态存储：首次写入为准、覆盖 mode/delay、Shell 兼容格式、清理
- 描述文件生成：结构、UUID、payload 校验
- Adobe 遥测屏蔽：列表解析（前缀/注释/去重/非法 token/BOM）、末尾追加与 SwitchHosts 标记前插入、跳过已在 hosts 中的域名（含 `::` IPv6 行）、幂等与刷新、与更新屏蔽块互不影响、移除仅清理托管块、恢复正常（托管块 + 其它工具屏蔽块 + 手工条目 + 混合行裁剪 + 空块标记清理 + 保留非 Adobe / 更新块 + 幂等）、拦截统计、状态与覆盖统计、列表缓存读写、无效 URL 拒绝
- 应用设置：默认地址、缺失/损坏设置文件回退默认、自定义地址保存与读回、去空白与非法地址回退、恢复默认、仅接受 http/https
- 全部恢复默认（`defaults`）：GUI 确认后调用 `mublock defaults`，停用定期复查 → 恢复系统更新（仅 mublock 的 hosts 块）→ 移除 mublock 的 Adobe 托管块 → 重置应用设置（清单地址 / 延迟档位 / 调试开关），不改其它应用的 hosts 条目
- hosts 恢复默认：默认 hosts 内容精确 9 行（localhost / broadcasthost / ::1，含制表符与空格对齐、结尾单换行）、`isDefaultHosts` 判定（多余空行 / 被屏蔽块改写均判否）、默认内容不含任何 Apple 或 Adobe 屏蔽域名
- XCTest 兼容性套件（`XCTestCompatibilityTests`）：对照原项目 Shell 测试 A 组（A1–A7、A10）的 hosts 行为、状态判定三态、`softwareupdate --list` 解析、托管偏好中性值、状态存储首次写入语义

> 原项目 Shell 测试 `tests/test-update-blocker.sh`（A 组）在本机同样 30 通过 / 0 失败 / 0 跳过。本机安装 Xcode 26.3 后 XCTest 模块可用，测试目标同时运行 Swift Testing 与 XCTest 两套框架。

---

## License

MIT。遵循原项目 [dennischancs/mac-block-updates](https://github.com/dennischancs/mac-block-updates) 的 MIT 许可，版权声明见 `LICENSE`。
