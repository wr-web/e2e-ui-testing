# 状态转换文档 · 自学习循环状态机

## 状态机定义

```
INIT ──首次运行────────────> PLAN
PLAN ──队列有 pending──────> RESEARCH
PLAN ──队列空──────────────> PLAN   （由 loop.sh 调 deepseek-v4-pro 再生成队列）
PLAN ──满足停止条件────────> DONE
RESEARCH ──研究完成────────> RECORD
RESEARCH ──失败────────────> PLAN   （任务标 failed，重试上限 2 次后跳过）
RECORD ──笔记+INDEX 写完───> REFLECT
REFLECT ──QUEUE/STATE 更新─> PLAN   （进入下一次迭代）
```

| 状态 | 职责 | 可迁移到 |
|------|------|----------|
| INIT | 初始化目录与文档 | PLAN |
| PLAN | 选任务 / 触发队列再生成 / 判断停止 | RESEARCH, DONE |
| RESEARCH | 研究一个任务（资料 / 源码 / 论文） | RECORD, PLAN(failed) |
| RECORD | 写知识笔记与 INDEX | REFLECT |
| REFLECT | 更新 QUEUE 与 STATE | PLAN |
| DONE | 循环结束 | — |

停止条件（满足其一）：达到 MAX_ITERS；存在 `.stop` 文件；连续 3 次迭代失败。

## 当前状态

state: PLAN
iteration: 40
last_task: T41
updated_at: 2026-07-21

## 转换日志（只保留最近 20 行）

| 时间 | 迭代 | 迁移 | 任务 | 备注 |
|------|------|------|------|------|
| 2026-07-21 | 21 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T22 | done；webfetch 3 页（ZAP AF 官方文档 + DDG 检索 + playwright-zap-dast raw README，均一次成功）；产出 T22-e2e-security-testing-zap.md |
| 2026-07-21 | 22 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T23 | done；webfetch 3 页（DDG 被反爬拦截，改直采 MapLibre test/README raw + Excalidraw tests 目录页，均成功）；产出 T23-wasm-canvas-webgl-e2e.md |
| 2026-07-21 | 23 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T24 | done；webfetch 3 页（Fowler 微前端长文 + MF 2.0 intro + manifest-snapshot 文档，均一次成功）；产出 T24-micro-frontend-e2e-orchestration.md（约 80 行）；队列已清空待再生成 |
| 2026-07-21 | 24 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T25 | done；webfetch 3 页（react.dev Suspense + renderToReadableStream + Next.js loading 文档，均一次成功）；产出 T25-streaming-ssr-rsc-e2e.md；新队列首任务 |
| 2026-07-21 | 25 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T26 | done；webfetch 3 页（Chrome 博客 + W3C 规范 + Selenium 文档，均一次成功）；产出 T26-webdriver-bidi-protocol.md（81 行） |
| 2026-07-21 | 26 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T27 | done；webfetch 1 页（Playwright CT 官方文档，一次成功）+ 本地 T19 衔接；产出 T27-playwright-component-testing.md（约 75 行） |
| 2026-07-21 | 27 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T28 | done；webfetch 3 次（DDG 检索 + futureagi 2026 指南成功，gretel raw 失败 1 次）；产出 T28-llm-test-data-generation.md（约 75 行） |
| 2026-07-21 | 28 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T29 | done；webfetch 3 次（Playwright a11y 文档 + axe-core 规则目录成功，axe-core-npm raw 失败 1 次但 API 已被文档覆盖）；产出 T29-accessibility-first-e2e.md（约 80 行） |
| 2026-07-21 | 29 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T30 | done；webfetch 3 页（Playwright mock 文档 routeWebSocket + Yjs document-updates + Playwright 多 context 隔离，均一次成功）；产出 T30-collaborative-realtime-e2e.md（约 85 行） |
| 2026-07-21 | 30 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T31 | done；webfetch 5 次（raw×2 transport error 改 GitHub 页面成功：Toxiproxy+GoReplay；principlesofchaos 一次成功）；产出 T31-chaos-resilient-e2e.md（约 95 行） |
| 2026-07-21 | 31 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T32 | done；webfetch 3 页（Playwright mock 文档 + Apollo Client Testing + Apollo APQ，均一次成功）；产出 T32-graphql-e2e-deep-dive.md（约 115 行） |
| 2026-07-21 | 32 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T33 | done；webfetch 3 页（Playwright auth 文档含原生 passkey API + CDP WebAuthn 域 + DDG 检索，均一次成功）；产出 T33-advanced-auth-flows-e2e.md（94 行） |
| 2026-07-21 | 33 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T34 | done；webfetch 3 页（promptfoo model-graded 文档 + DeepEval quickstart 成功，RAGAS getstarted 内容稀薄仅作索引）；产出 T34-ai-native-features-e2e.md（94 行） |
| 2026-07-21 | 34 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T35 | done；webfetch 3 页（Playwright emulation 文档 + FormatJS CLI 文档 + RTL Styling 101，均一次成功）；产出 T35-i18n-l10n-automated-e2e.md（约 90 行） |
| 2026-07-21 | 35 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T36 | done；webfetch 3 页（CDP Network 域 + W3C BiDi 规范 + Playwright SW 文档，均一次成功）；产出 T36-cdp-bidi-network-emulation.md；队列已清空待再生成 |
| 2026-07-21 | 36 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T37 | done；webfetch 3 页（MDN VT API 总览 + Chrome 实现指南 + MDN ViewTransition 接口，均一次成功）；产出 T37-view-transitions-api-e2e.md（约 100 行） |
| 2026-07-21 | 37 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T38 | done；webfetch 4 次（Playwright SW + web.dev 生命周期一次成功；Workbox testing 页 404 改 background-sync 模块页成功）；产出 T38-pwa-offline-first-e2e.md（约 75 行） |
| 2026-07-21 | 38 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T39 | done；webfetch 3 页（MDN Popover API + Chrome command/commandfor + Chrome customizable select，均一次成功）；产出 T39-modern-html-declarative-api-e2e.md（74 行） |
| 2026-07-21 | 39 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T40 | done；webfetch 3 页（web.dev INP + Lighthouse user-flows 文档 + web-vitals README，均一次成功）；产出 T40-core-web-vitals-inp-e2e.md（72 行） |
| 2026-07-21 | 40 | PLAN→RESEARCH→RECORD→REFLECT→PLAN | T41 | done；webfetch 4 次（React Component API + Playwright events + Sentry Replay 三页成功，Playwright class-page 锚点页 transport error 1 次改 events 页）；产出 T41-error-boundary-crash-recovery-e2e.md（79 行） |
