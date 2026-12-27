# BrewTea 设计理念与迁移规范（2.1）

> 这是一份**自我包含**的设计规范：不依赖任何第三方 UI 库或历史对话，交给其他 AI 即可照此改进别的 SwiftUI 项目。

---

## 一、一句话定位

**原生 SwiftUI / AppKit 打底，浅色简约、低视觉重量、苹果原生感**——用一套集中定义的 token 收敛全 App 的间距、圆角、描边、字重和对比度，而不是靠换肤或堆装饰。

三个关键词，按优先级排序：

1. **原生优先**：系统控件与语义色是基座，外部依赖为零；
2. **克制**：层次靠留白、字重和 1px 细描边，不靠彩色阴影、粗边框、强渐变；
3. **一致**：所有视觉数值只有一个来源（token），界面代码禁止写魔法数字。

---

## 二、五条核心原则

### 1. 原生优先，零第三方 UI 依赖
- 只用 `SwiftUI` + 必要的 `AppKit` 桥接（如 `NSViewRepresentable` 的窗口拖拽、`NSWorkspace` 取图标、`NSColor` 取系统色）。
- **不引入**第三方设计系统 / 组件库（自绘控件的 UI 框架）：它们不随系统升级自动演进，还带来 44pt 最小触控目标撑破密集列表行、额外 bundle、依赖分发等连锁麻烦。
- 结论：用系统原生控件，自己只维护 token 和少量薄封装。

### 2. 单一 token 来源（`AppTheme`）
- 一个 `AppTheme` 结构体持有 `colors / spacing / button / textField / card / alert / tag / pageHeader / typography / opacity / border / motion`。
- 通过 `@Environment(\.appTheme)` 注入，所有视图、共享组件**只读 token**，不写死 `16`、`Color.black.opacity(0.05)` 这类值。
- 想整体调风格、适配深浅色，只改 `AppTheme.system` 一处。

### 3. 浅色简约的表面语言
- **底色**：系统语义色（`windowBackgroundColor` / `controlBackgroundColor` / `.primary` / `.separator`），自动跟随深浅色与强调色设置。
- **描边**：`hairline (1pt)` + `separator.opacity(0.06)`（深色 0.16），几乎看不见，只负责把卡片从背景里"托"出来。
- **阴影**：`black.opacity(0.06)`（深色 0.16），`radius = 12`，`y = 4`；**平时无阴影，hover 才淡入**。
- **填充**：`Color.primary.opacity(0.055)` 作为轻量面（chip、图标底、徽标底），不用实心彩色块。
- **彩色只做点缀**：品牌橙 `#E67014` 只出现在选中态、图标、状态圆点、主按钮；大面积中性色打底。

### 4. 层次靠留白与字重，不靠重装饰
- 间距统一走语义刻度：页面边距 `screenEdge 24`、区块间 `section 20`、常规项 `item 12`、紧凑项 `compactItem 8`。
- 字号只用 5 档：`body 13` / `callout` / `caption` / `headline` / `title2`；标题用 `.title2.weight(.semibold)`，正文 13pt，辅助说明 `.caption` + `.secondary`。
- 彩色主按钮（prominent）**只留给全页唯一的主操作**；其余操作一律走浅底描边（secondary）或纯文字（borderless）。
- 概览、维护工具这类页面：**去掉厚重彩色阴影**，同类操作视觉重量拉平。

### 5. 可用性与行为是不可谈判的护栏
- 快捷键、VoiceOver 标签/值/操作、键盘聚焦、`Return`/`Space` 行为、sheets/弹窗交互，一个都不能少。
- 迁移是**受约束的替换**，不是重写：不动业务逻辑、数据流、命令执行、缓存、通知、本地化。

---

## 三、Token 规范（可直接复制到其他项目）

### 刻度（`AppSpacing` / `AppRadius` / `AppBorder`）
| 类别 | 值 |
|---|---|
| 间距 | `xxs 4` `xs 6` `sm 8` `md 12` `lg 16` `xl 20` `xxl 24` `xxxl 32` `huge 40` `massive 48` |
| 圆角 | `md 8` `lg 12` `xl 16` `continuous 20`（全部 `.continuous` 连续曲率） |
| 描边 | `hairline 1` |

### 语义间距
| Token | 值 | 用途 |
|---|---|---|
| `spacing.screenEdge` | 24 | 页面左右边距 |
| `spacing.section` | 20 | 大区块间距 |
| `spacing.item` | 12 | 常规行/组间距 |
| `spacing.compactItem` | 8 | 紧凑控件、图标与文字间 |

### 组件尺寸与字体
| Token | 值 |
|---|---|
| `card` | 圆角 12、内边距 16 |
| `button` | 圆角 8、字体 13 medium（小号控件 12） |
| `textField` | 水平内边距 12、字体 13 |
| `alert` | 内边距 12、圆角 12、正文 `.callout` |
| `tag` | 字体 10.5 semibold |
| `pageHeader` | 标题-副标题间距 4、副标题 13 |

### 透明度与动效
| Token | 值 | 用途 |
|---|---|---|
| `opacity.full` | 1.0 | 正常 |
| `opacity.disabled` | 0.45 | 禁用态 |
| `opacity.subtleFill` | 0.06 | 轻填充、浅描边、淡阴影 |
| `opacity.pressedSecondary` | 0.16 | 按下/hover 强调、深色描边 |
| `opacity.labelOnAccentSecondary` | 0.72 | 主色上的次要文字 / 按下透明度 |
| `motion.quick` | 0.16s | hover / 按下过渡（`.easeOut`） |

### 颜色
| Token | RGB | 说明 |
|---|---|---|
| `accent` | 0.90, 0.44, 0.08（#E67014） | 品牌橙：选中态、主操作、图标 |
| `destructive` / `red` | 0.88, 0.26, 0.22 | 危险、错误 |
| `success` / `green` | 0.16, 0.63, 0.36 | 成功、已连接 |
| `blue` | 0.21, 0.47, 0.90 | Cask / 信息 |
| `purple` | 0.52, 0.36, 0.86 | 辅助分类 |
| `teal` | 0.09, 0.60, 0.62 | 辅助分类 |
| 表面 | 系统 `windowBackgroundColor` / `controlBackgroundColor` | 自动适配深浅色 |
| 文字 | `.primary` / `.secondary` | 对比度优先 |

---

## 四、共享组件清单（`Views/Components.swift`、`AppControls.swift`）

| 组件 | 职责 | 关键约束 |
|---|---|---|
| `Card` | 卡片容器：token 内边距 + `glassSurface` | 不写死圆角/内边距 |
| `Panel` | 无内边距的贴边面板 | 用于列表/设置分组 |
| `PageHeader` | 页标题 + 副标题 + 右侧操作区 | 标题 `.isHeader` 无障碍特征 |
| `EmptyStateView` | 空状态：图标容器 + 标题 + 说明 + 可选动作 | 图标底 `fillPrimary` + 细描边 |
| `ErrorBanner` | 错误横幅：`destructive` 浅底 + 细描边 | 关闭按钮必须带"关闭提示"标签 |
| `TagLabel` | 胶囊标签 | **高对比文字**（`labelPrimary`）+ 语义色圆点，不用浅色文字叠浅底 |
| `AppBadge` | 计数徽标 | monospacedDigit，accent/neutral 两态 |
| `AppButton` | 原生 `Button` 的 token 封装 | `secondary / borderless / destructive / prominent` 四角色 |
| `AppTextField` | 原生 `TextField` + 语义标签 | `.roundedBorder`，只注入字体与间距 |
| `SearchField` | 胶囊搜索框 | 原生 `TextField(.plain)` + 清除按钮无障碍标签 |
| `GlassButtonStyle` | 次要按钮样式 | 浅底 + 细描边 + hover 淡入 |
| `GlassProminentButtonStyle` | 主按钮样式 | 仅用于唯一主操作 |
| `GlassIconButtonStyle` | 圆形图标按钮 | 顶栏/工具栏用，无重阴影 |
| `FilterChip` | 筛选胶囊 | on/off 用 `isSelected` 无障碍特征 + 值 |
| `GlassSegmentedControl` | 分段控件 | `matchedGeometryEffect` 选中滑块 |

---

## 五、页面级排版规则（精修要点）

1. **左右列对齐**：两列卡片用 `HStack(alignment: .top)`，子视图 `.frame(maxHeight: .infinity)` **写在 `.frame(width:)` 之前**，保证顶部对齐且等高。
2. **统计卡**：`LazyVGrid` 固定 4 列，卡内 `HStack` 标题+角标图标，数值用 `.system(size: 24~28, weight: .bold, design: .rounded)`，副标题 `.caption2` 次要色；间距全部走 `spacing`。
3. **空状态密度**：文案收紧，`VStack(spacing: item)`，说明文字 `.callout` + 次要色，动作按钮只放一个。
4. **环境/状态信息**：标签文字用 `labelPrimary`，状态色只给圆点和描边，避免"浅色字 + 浅色底"发虚。
5. **顶部与快捷操作**：图标按钮用 `borderless` / `GlassIconButtonStyle`，去掉厚重阴影；页面唯一主按钮才用 `prominent`。
6. **侧边栏**：不重复页面名作为分组标题；选中态用白色胶囊（深色半透明）+ 轻阴影；计数用 `AppBadge`。
7. **维护工具类页面**：四个操作按钮视觉重量拉平，改为浅底 + 细描边（`GlassButtonStyle(tint:)`），不要四个彩色实心块各配彩色阴影。

---

## 六、其他 AI 的执行流程（受约束迁移）

1. **先盘点**：扫描所有视图文件，列出颜色/间距/圆角/字体的硬编码值，以及可替换的控件清单。
2. **建 token 层**：新增 `AppTheme.swift` + `AppControls.swift`，把刻度、语义 token、环境注入写全，默认值就是浅色简约风。
3. **注入根视图**：根视图 `.environment(\.appTheme, AppTheme.system)`；保留原有的深浅色 / 跟随系统设置（`.preferredColorScheme`），不要覆盖用户的主题选择。
4. **先迁共享组件**：`Card` / `PageHeader` / `EmptyStateView` / `TagLabel` / `ErrorBanner` / 按钮样式，把散落的魔法数字替换为 token。
5. **逐屏替换原生控件**：只替换**语义完全对应**的控件；密集列表行、需要键盘聚焦 / `Return` / `Space` / VoiceOver 操作的行、带分隔线的自定义面板，**保持原生，但样式走 token**。
6. **逐页精修**：按第五节清单处理对齐、密度、对比度、视觉重量。
7. **验证**：`swift build` 零警告、`swift test` 全绿；检查快捷键 / 无障碍标签数量未减少；确认无第三方 UI 依赖残留。

### 红线
- 不改业务逻辑、数据流、命令执行、缓存、通知、更新检查。
- 不改 `Localizable` / 本地化 key；不删快捷键与 VoiceOver 标签。
- 不改导航结构、页面数量、功能入口、多选/筛选/排序/详情/sheet 行为。
- 不引入新依赖；不强行把 `NavigationSplitView` 换成 tab 栏。
- 不删除原 `LICENSE` / `NOTICE` 等许可文件。

---

## 七、可直接粘贴给其他 AI 的 Prompt

```
请对 <项目路径> 做一次「浅色简约风、原生优先」的 UI 精修，规则如下：

【定位】原生 SwiftUI/AppKit 打底，浅色简约、低视觉重量、苹果原生感；不引入任何第三方 UI 库。

【Token 层】新建 AppTheme.swift，通过 @Environment(\.appTheme) 注入，包含：
- 间距刻度 4/6/8/12/16/24/32/40/48；圆角 8/12/16/20（.continuous）；描边 1pt
- 语义间距：页面边距 24、区块 20、常规项 12、紧凑项 8
- 颜色：品牌橙 #E67014（accent）、红 #E04238、绿 #29A15C、蓝 #3578E6、紫 0.52/0.36/0.86、青 0.09/0.60/0.62；表面用系统语义色
- 透明度：disabled 0.45、轻填充/淡描边 0.06、强调 0.16；动效 0.16s easeOut
- 卡片圆角 12 / 内边距 16；按钮字体 13 medium；正文字体 13

【样式规则】
- 卡片：系统背景 + 1pt 细描边（separator 6% 透明度）+ 阴影 black 6%、radius 12、y 4；hover 才淡入
- 层次靠留白、字重、细描边；彩色只做点缀（选中态、图标、状态圆点、唯一主按钮）
- 彩色实心主按钮只留给全页唯一主操作，其余操作走浅底描边或纯文字
- 两列卡片必须顶部对齐且等高（HStack(alignment:.top) + 先 maxHeight:.infinity 再 width）
- 标签文字用 .primary 高对比，状态色只给圆点，避免浅字叠浅底

【护栏】
- 不引入、不修改任何新依赖；不动业务逻辑、数据流、命令执行、缓存、通知、本地化
- 保留全部快捷键、VoiceOver 标签/值/操作、键盘聚焦与 Return/Space 行为
- 不改导航结构、页面数量、功能入口、sheet/弹窗行为
- 密集列表行与带键盘交互的控件保留原生，但样式走 token
- 先迁共享组件，再逐屏替换语义对应的控件，最后按页精修并跑 swift build / swift test 验证
```

---

## 八、已知取舍（不要反复踩）

- **不用第三方设计系统**：不少组件库在 macOS 上强制 ≥44pt 最小触控目标，塞进密集列表行会撑破行高；且自绘控件不随系统升级演进。保持零依赖后，换电脑零配置、CI 零适配。
- **不把 `NavigationSplitView` 换成 tab 栏**：保留 macOS 桌面导航语义。
- **深浅色/跟随系统**：保留 `preferredColorScheme` 逻辑，`AppTheme` 本身用系统语义色，自动适配。
- **CI 要求**：平台下限 `.macOS(.v15)`，Runner 需 `macos-15`。
