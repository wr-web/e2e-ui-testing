# 已学主题索引（队列再生成时用于去重）

| 任务ID | 主题 | 日期 | 文件 |
|--------|------|------|------|
| T01 | Playwright 最佳实践：locator/auto-wait/web-first 断言/trace/codegen | 2026-07-21 | T01-playwright-best-practices.md |
| T02 | 任务流编排：三层结构（原子→任务→场景）、POM vs Screenplay vs DSL 选型 | 2026-07-21 | T02-task-flow-orchestration-patterns.md |
| T03 | MBT/状态机生成操作序列：顶点断言/边动作、生成器+停止条件、CI 双层策略 | 2026-07-21 | T03-model-based-testing-state-machines.md |
| T04 | VLM UI 测试：plan/ground 分层、DOM+视觉混合 grounding、SoM、知识库与里程碑断言 | 2026-07-21 | T04-vision-driven-ui-testing.md |
| T05 | 自愈定位器：三层防御（优先级梯度/运行期回退+相似度自愈/回填闭环）、score-cap 与负向断言禁自愈 | 2026-07-21 | T05-self-healing-locators.md |
| T06 | token 高效 AI 测试：可访问×可见×可交互三重过滤索引化清单、change observation diff、SoM 兜底 | 2026-07-21 | T06-token-efficient-ai-testing.md |
| T07 | flaky 治理：actionability 自动等+auto-retry 断言消抖、retries 三分类与 quarantine、四层归因 triage | 2026-07-21 | T07-flaky-test-governance.md |
| T08 | 用例自动生成双轨：codegen 录制（含断言/认证态/仿真旗标）+HAR 网络层回放 +MCP 快照驱动 AI 生成 | 2026-07-21 | T08-auto-test-generation.md |
| T09 | opencode 测试体系：仓内 test/AGENTS.md 规约、asyncDispose 隔离 fixture、就绪信号替代 sleep、录制回放假 LLM | 2026-07-21 | T09-opencode-testing-design.md |
| T10 | agent UI 操作链路：Observe-Decide-Act-Post 四段式、eval 内嵌断言、动作批、judge 验收、loop 检测 | 2026-07-21 | T10-agent-observe-decide-act-loop.md |
| T11 | 测试基准启发：状态校验替代轨迹匹配、双层断言（里程碑定位+终态判定）、用例四元组 setup/eval 解耦 | 2026-07-21 | T11-ui-benchmarks-test-design.md |
| T12 | 视觉回归：像素 diff 守门+VLM 语义裁决两级漏斗、基线同构环境/stylePath mask、里程碑截图 | 2026-07-21 | T12-visual-regression-ai-image-diff.md |
| T13 | 移动/桌面 vs Web e2e：无障碍树统一观测+意图级 DSL 三层抽象、Maestro 内建容错、Appium 四层架构 | 2026-07-21 | T13-mobile-desktop-e2e-unified-abstraction.md |
| T14 | 测试数据与环境隔离：fixture 数据契约、workerIndex 命名空间、确定性种子函数、并行/分片控制 | 2026-07-21 | T14-test-data-management-isolation.md |
| T15 | Agentic e2e：act/extract/observe/agent 确定性梯度、AI 动作缓存自愈、.after() 确定性断言、observe dry-run | 2026-07-21 | T15-agentic-ai-e2e-testing.md |
| T16 | 测试影响分析三层选择：--only-changed/--last-failed/--test-list、Nx affected 依赖图、Meta ML 预测（2×降本、99.9% 捕获） | 2026-07-21 | T16-test-impact-analysis-selection.md |
| T17 | API mocking 三层防御：Playwright route/HAR/WebSocket、MSW 跨环境 handlers、Pact 消费者驱动契约防漂移 | 2026-07-21 | T17-api-mocking-contract-testing.md |
| T18 | e2e 并行/分片：fullyParallel 测试级并行、--shard+blob 合并报告、workerIndex 隔离、JSON 时长权重装箱 | 2026-07-21 | T18-e2e-performance-parallel-sharding.md |
| T19 | 测试分层 ROI：组件交互测试 vs 全链路 e2e 边界 | 2026-07-21 | T19-testing-trophy-revisited-component-vs-e2e.md |
| T20 | e2e 可观测性：OTel trace 关联测试步与后端链，traceparent 注入 + span 断言 + retain-on-failure 成本门控 | 2026-07-21 | T20-e2e-observability-otel-traces.md |
| T21 | 反自动化对抗四层：stealth evasions→rebrowser CDP 源码 patch，测试旁路优先，bot-blocked 独立归因 | 2026-07-21 | T21-anti-bot-detection-stealth.md |
| T22 | e2e 安全集成：ZAP 代理被动扫描搭车 e2e 流量、storageState 双用、AF YAML+exitStatus CI 门禁 | 2026-07-21 | T22-e2e-security-testing-zap.md |
| T23 | 画布类 e2e：断言语义状态优先像素、相对坐标事件流+shortcut、就绪信号、确定性渲染 render tests | 2026-07-21 | T23-wasm-canvas-webgl-e2e.md |
| T24 | 微前端 e2e 编排：render/unmount 契约+mf-manifest 静态校验、挂载等待、黄金旅程三档环境、共享 fixture custodian | 2026-07-21 | T24-micro-frontend-e2e-orchestration.md |
| T25 | 流式 SSR/RSC e2e：Suspense 三段式断言、300ms reveal 批窗不究次序、流内状态信号、route 延迟造乱序 | 2026-07-21 | T25-streaming-ssr-rsc-e2e.md |
| T26 | WebDriver BiDi 新范式：WS 双向协议+事件订阅替代轮询断言、addIntercept CDP-free 拦截、userContext 协议级隔离 | 2026-07-21 | T26-webdriver-bidi-protocol.md |
| T27 | Playwright CT：mount/Node↔browser 序列化边界/story 包装/hooksConfig 注入/router+MSW、CT vs e2e 决策矩阵 | 2026-07-21 | T27-playwright-component-testing.md |
| T28 | LLM 测试数据生成：3 模式(persona/taxonomy/evolution)+4 级过滤(去重/跨家族 judge/塌缩门/抽检)+真实分布校准 | 2026-07-21 | T28-llm-test-data-generation.md |
| T29 | 无障碍优先 e2e：AxeBuilder 步骤级 include 扫描、WCAG tag/impact 分级门禁、违规指纹快照基线、axe 规则反哺定位鲁棒性 | 2026-07-21 | T29-accessibility-first-e2e.md |
| T30 | 实时协作 e2e：多 context 角色编排、routeWebSocket 中间人注入/延迟/丢弃、CRDT stateVector 收敛断言、双视角步骤断言 | 2026-07-21 | T30-collaborative-realtime-e2e.md |
| T31 | 混沌 e2e：Toxiproxy toxics 确定性注入+步骤锚定、稳态=流程完成度、/reset 清理纪律、GoReplay 生产流量镜像回放 | 2026-07-21 | T31-chaos-resilient-e2e.md |
| T32 | GraphQL e2e：operationName 分派 mock、MockedProvider 四态矩阵+缓存同构、APQ 哈希握手断言、routeWebSocket 订阅生命周期 | 2026-07-21 | T32-graphql-e2e-deep-dive.md |
| T33 | 高级认证 e2e：登录一次+storageState 复用三档（UI/API注入/Mock IdP）、passkey 虚拟认证器播种与失败旋钮、TOTP 确定性 MFA、跨域 SSO 会话编织 | 2026-07-21 | T33-advanced-auth-flows-e2e.md |
| T34 | AI 原生功能 e2e：断言成本梯度（锚定→embedding→judge）、context-recall/relevance/faithfulness RAG 三件套、golden 基线回归、mock LLM 保主流程确定性 | 2026-07-21 | T34-ai-native-features-e2e.md |
| T35 | i18n/l10n e2e：locale×黄金流程矩阵+pseudo-locale 门禁（en-XA 漏翻/截断/RTL 序三合一）、formatjs verify 静态前置、Intl-oracle 格式断言、RTL 成对快照 | 2026-07-21 | T35-i18n-l10n-automated-e2e.md |
| T36 | CDP/BiDi 深度网络模拟：emulateNetworkConditionsByRule 按 URL 首命中限速+overrideNetworkState 分离 navigator 态、BiDi addIntercept/failRequest 降级三段式、SW 激活等待与 bypass 归因、offline-first 按序流程剧本 | 2026-07-21 | T36-cdp-bidi-network-emulation.md |
| T37 | View Transitions e2e：updateCallbackDone/ready/finished 三 promise 作断言锚点、addInitScript 钩子化 __vt 有序日志、skipTransition/禁动画双层用例分离、overlay 吞点击须等 finished、reduced-motion/Firefox 降级成对断言 | 2026-07-21 | T37-view-transitions-api-e2e.md |
| T38 | PWA/offline-first e2e：SW 激活等待第 0 步就绪信号、request.serviceWorker() 事件归因+fromServiceWorker 接管断言、Cache 三件套快照、sync 三法注入（测试钩子 replayRequests 确定性首选）、beforeinstallprompt 真实/合成双轨 | 2026-07-21 | T38-pwa-offline-first-e2e.md |
| T39 | 声明式 API e2e：popovertarget/commandfor 作语义定位钩子、ToggleEvent/close/command 事件作步进锚点、:popover-open/[open]/::backdrop 状态断言、dialog returnValue 确认流、base-select 双层用例+feature-detect 降级对 | 2026-07-21 | T39-modern-html-declarative-api-e2e.md |
| T40 | CWV/INP 性能 e2e：web-vitals attribution 注入+步骤级交互归因、INP 三段式延迟与 200/500 阈值、CLS 会话窗口、LCP sub-parts 定位链、Lighthouse user-flow 三模式选择、预算金丝雀门禁 | 2026-07-21 | T40-core-web-vitals-inp-e2e.md |
| T41 | 错误边界与崩溃恢复 e2e：getDerivedStateFromError+componentDidCatch 双层机制与 dev/prod 冒泡差异、pageerror/console/crash 三事件探针按步归因、Sentry Replay 错误缓冲采样+envelope 本地拦截断言、崩→降级→恢复→续跑闭环 | 2026-07-21 | T41-error-boundary-crash-recovery-e2e.md |
