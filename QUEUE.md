# 任务队列文档 · 前沿 e2e/ui 测试研究任务

## 维护规则（队列再生成时必读）

- 维护模型：opencode-go/deepseek-v4-pro（由 loop.sh 调用）；执行模型 opencode-go/kimi-k3 按 PROMPT.md 消费本队列。
- 触发再生成：任务表中无 `pending` 任务时，由 loop.sh 调用维护模型补充 8~12 个新任务。
- 再生成前必读 `knowledge/INDEX.md`，禁止与已学主题重复；新任务要站在已学内容之上，向更深处、更新处推进（新工具版本、新论文、新工程实践）。
- 只修改本文件，不创建其他文件；可将 `done` 行压缩归档为一行汇总，保持文件精简。
- 优先级定义：P0 = 直接服务"按序操作 UI 控件的核心流程完整测试"；P1 = 质量 / 稳定性 / 效率方法；P2 = 前沿探索。
- 状态取值：pending / in_progress / done / failed。
- 任务 ID 递增（T01、T02…），不得复用已用 ID。

## 任务表

| ID | 优先级 | 状态 | 研究主题 | 产出文件 |
|----|--------|------|----------|----------|
| —— | —— | 已归档 | T01~T36 全部 done，参见 knowledge/INDEX.md（Playwright 最佳实践→CDP/BiDi 网络模拟，共 36 篇） | —— |
| T37 | P0 | done | View Transitions API e2e：startViewTransition 跨页/同页动画的就绪信号与完成断言、capture 快照伪元素覆盖、transition.skipTransition() 降级路径、Mozilla/Chrome 差异适配 | knowledge/T37-view-transitions-api-e2e.md |
| T38 | P0 | done | PWA/offline-first e2e 全生命周期：install→activate→fetch 事件链编排、Cache Storage API 断言、Background Sync/Periodic Sync 触发注入、App Manifest 安装性验证、beforeinstallprompt 自动化 | knowledge/T38-pwa-offline-first-e2e.md |
| T39 | P0 | done | 现代 HTML 声明式 API e2e（Popover/Dialog/Invoker）：popovertargetaction/commandfor 属性驱动交互、::backdrop 层叠断言、invoker 指令与表单关联、SelectMenu 组件自定义 option 流 | knowledge/T39-modern-html-declarative-api-e2e.md |
| T40 | P1 | done | Core Web Vitals / INP 性能 e2e 监控：Interaction to Next Paint 事件延迟采集、LCP/LCP sub-parts 时序链、CLS 布局偏移累计窗口、Lighthouse user-flow 插桩、性能金丝雀门禁 | knowledge/T40-core-web-vitals-inp-e2e.md |
| T41 | P1 | done | 错误边界与崩溃恢复 e2e：React ErrorBoundary 捕获链逐层断言、全局 error/unhandledrejection 事件织入、错误上报 SDK 回放验证、Sentry/DataDog span 关联测试步、优雅降级 UI 就绪性 | knowledge/T41-error-boundary-crash-recovery-e2e.md |
| T42 | P1 | pending | replay.io 时间旅行调试 + e2e 流水线集成：录制回放调试根因、CI 环境 replay 浏览器部署、flaky 归因时间回溯、日志与录屏时间码对齐、replay devtools API 程序化提取 | knowledge/T42-replay-time-travel-e2e.md |
| T43 | P1 | pending | OpenAPI/Schema 契约驱动 e2e 生成管线：OpenAPI operationId→e2e 步骤映射、请求/响应 schema 断言生成器、GraphQL schema→操作覆盖矩阵、contract-first 双向追溯（spec↔test↔code） | knowledge/T43-contract-driven-e2e-generation.md |
| T44 | P2 | pending | 去中心化/本地优先应用 e2e：WebRTC P2P 信令模拟、IndexedDB/y-crdt 离线编辑同步、CRDT 冲突合并策略覆盖、local-first 断网→重连状态还原、多 peer 无中心收敛 | knowledge/T44-decentralized-local-first-e2e.md |
| T45 | P2 | pending | 现代浏览器能力 API 权限 e2e：Permission API 动态授予/撤销/提示态、File System Access API 文件读写句柄持久化、Clipboard API 异步读写、Web Share/Web Lock API 上下文隔离 | knowledge/T45-permission-fsa-clipboard-api-e2e.md |
| T46 | P2 | pending | 绿色计算与碳感知测试套件优化：测试执行能耗估算模型、CI 碳强度时段调度、死测试/冗余测试检测与裁剪、基于变更的风险驱动按需执行、碳账本审计 pipeline 集成 | knowledge/T46-green-carbon-aware-testing.md |

(End of file - total 33 lines)
