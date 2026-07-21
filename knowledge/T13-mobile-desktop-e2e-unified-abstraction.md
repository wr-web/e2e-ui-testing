# T13 · 移动端/桌面端 e2e 与 Web 方案差异及统一抽象

## 1. 一句话结论

Web 与移动/桌面 e2e 在"按序操作控件 + 逐步断言"的意图层完全一致，差异只在观测层（DOM vs OS 无障碍树）与驱动层（CDP vs WebDriver Driver vs 设备低层输入）；以「无障碍树统一观测 + 意图级 DSL + 可插拔驱动」三层抽象，一套用例意图可跨端落地。

## 2. 核心方法

### 三类技术栈

- **Web（Playwright 类，见 T01）**：进程内协议（CDP）驱动，DOM 定位（role/text/test-id），actionability 自动等待，browser context 秒级隔离重置。
- **Appium（移动+桌面）**：W3C WebDriver 协议；四层架构 = Core（协议）+ Driver（每平台一个：Android UiAutomator2、iOS XCUITest，另有 Windows/Mac 桌面 driver）+ Client（JS/Java/Python/Ruby/.NET 绑定）+ Plugin（扩展核心功能）。跨平台 = 同一协议换 Driver。
- **Maestro（移动为主，兼 Web）**：黑盒 "arm's length" 哲学——不碰 App 源码，用 OS 自带 Accessibility Tree 观测、低层设备命令模拟人手（tap/swipe/输入）；同一套 YAML Flow 跑 Native iOS/Android/RN/Flutter，且可越出 App 操作权限弹窗、系统设置、通知。

### Maestro 关键机制

- **声明式 YAML Flow**：步骤读起来像英文清单，天然是"按序操作"的任务流 DSL（与 T02 的 DSL 路线同构）。
- **Built-in Tolerance**：自动等屏幕 settle / 内容加载，消灭手写 `sleep()`——把 T07 的等待消抖内建进引擎。
- **惯用命令**：`scrollUntilVisible` 模拟人眼找元素，替代脆弱坐标逻辑与手写循环。
- **模块化**：Subflow（登录等公共序列复用）、Hooks（`onFlowStart` 清缓存 / `onFlowComplete` 登出）、受限 JS 沙箱（动态数据，无文件系统访问）。
- **工作流三件套**：Studio（镜像屏幕点选生成 YAML、边点边执行）→ CLI（CI 主执行器）→ Cloud（多虚拟设备并行）。

### 与 Web 的本质差异（设计必须感知）

| 维度 | Web | 移动/桌面 |
|------|-----|-----------|
| 观测 | DOM（可访问性树同源） | 只有 OS 无障碍树；Flutter/自绘 UI 需 Semantics 语义标注才可见 |
| 定位 | role/text/test-id | accessibility id / text（RN testID、Android resource-id 即语义标注） |
| 环境重置 | context 秒级隔离 | 重装 App / clearState，重置重；权限弹窗属系统层 |
| 稳定性 | auto-wait 成熟 | 动画/设备性能抖动多 → Maestro 内建容错 或 Appium 显式等待 |
| 动作 | click/fill | tap/swipe/longPress/scroll/物理键/系统对话框 |

### 统一抽象（三层）

1. **意图层（跨端共享）**：`tapOn / inputText / assertVisible / scrollUntilVisible`——YAML 或 DSL 表达，与平台无关。
2. **解析层（无障碍优先）**：元素统一解析为语义查询；Web 走 role→可访问性树，移动端走 accessibility tree；语义 miss 才回退 text/坐标（沿用 T05 梯度回退）。
3. **驱动层（可插拔）**：Playwright / Appium+Driver / Maestro CLI 三选一，用例不感知。

## 3. 对核心流程测试的落地启示

- 核心流程（登录→浏览→下单）用意图级 DSL 写一次，Web 与移动各接一个驱动适配器即可双端复用；`assertVisible/assertText` 属意图层，天然共享。
- 公共序列抽 Subflow + `onFlowStart` Hook，等价于 Web 的 fixture/storageState（T02/T09 的模式平移）。
- 执行器优先选"内建容错"型（Maestro / Playwright）；走 Appium 路线则封装统一 waitFor 助手，禁止散落 sleep。
- 权限弹窗、系统通知是移动特有步骤：流程编排需预留"系统层操作"步骤类型，黑盒框架（Maestro）在此优于进程内方案。

## 4. token 效率要点

- 无障碍树是移动端天然的 DOM 压缩产物：序列化给 LLM 的元素清单比截图小一个量级，与 T06"三重过滤索引化清单"同一思路。
- 统一观测格式 = 无障碍树清单，AI 驱动测试的提示词模板可跨端复用，只换动作词表（T10 链路的跨端化）。
- YAML 意图层用例即低 token 产物：给 AI 传 Flow 文件即可，无需传驱动实现代码。

## 5. 可复用清单

- **工具**：Maestro（YAML flow + Studio 录制 + Cloud 并行）；Appium 2.x（server + uiautomator2/xcuitest driver + 各语言 client）；Playwright（Web 端基准）。
- **模式**：意图→解析→驱动三层架构；Subflow/Hooks 复用；惯用命令替代手写循环；"系统层操作"步骤类型。
- **骨架（Maestro flow）**：

```yaml
appId: com.example.app
onFlowStart:
  - clearState
---
- launchApp
- tapOn: "登录"
- inputText: "user@example.com"
- tapOn: "提交"
- assertVisible: "欢迎回来"
- scrollUntilVisible:
    element: "历史订单"
```

## 6. 参考来源

- https://docs.maestro.dev/get-started/how-maestro-works.md（arm's length、YAML Flow、内建容错、Studio/CLI/Cloud）
- https://docs.maestro.dev/（Maestro 文档索引，mobile+web 自动化定位）
- https://appium.io/docs/en/latest/intro/（Core/Driver/Client/Plugin 四层架构、WebDriver 协议、多平台含桌面）
