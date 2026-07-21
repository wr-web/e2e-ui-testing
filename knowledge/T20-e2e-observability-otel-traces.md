# T20 e2e 可观测性：OpenTelemetry traces 关联测试步与后端调用链

## 1. 一句话结论

把每个 Playwright 测试/step 包成 OTel span，并经 W3C `traceparent` 头注入浏览器请求，使"点击→前端 fetch→后端微服务→DB"收进同一条 trace；失败时从 UI 症状（超时/转圈）沿瀑布图直达后端根因，还可对 span 属性做断言，实现"真·端到端"验证。

## 2. 核心方法（要点式）

### 问题定义
- Playwright 只见前端：checkout 流经 4 个微服务时，测试超时只剩"无限 spinner"截图，后端是黑盒（montelli.dev 案例）。
- 传统补救靠猜 + 翻分散日志；OTel 把测试执行与分布式调用链编入同一 trace。

### 机制 A：reporter + fixture（OSS：endformdev/playwright-opentelemetry）
- reporter：按测试导出 OTLP span 到任意后端（Honeycomb/Tempo/Jaeger），`OTEL_EXPORTER_OTLP_ENDPOINT/HEADERS` 环境变量可配。
- fixture：`propagateTraceHeaders: true`（默认开）给浏览器请求注入 `traceparent`，下游后端 span 自动成为 Playwright 测试 trace 的子节点。
- 保留策略跟随 Playwright `trace`（on / retain-on-failure / on-first-retry / off），可按 endpoint 单独覆盖——控制成本的关键旋钮。
- 根 span `playwright.test` 携带 `test.case.title`、`code.file.path`、`code.line.number`、status 等属性。
- `storeTraceZip: true` 本地落盘：OTLP JSON + manifest + 截图，配套 trace viewer（hosted 或 `npx @playwright-opentelemetry/trace-viewer`）。
- trace ID 写入 `TestResult.annotations`（type=`playwrightOpentelemetryTraceId`），后续 reporter / AI 工具可按 ID 回查。
- 关键约束：测试遥测与被测应用遥测须发往**同一** trace backend，否则缺根 span。

### 机制 B：trace-based 断言（Tracetest × Playwright，商业功能）
- `@tracetest/playwright`：`beforeAll` 建实例并 `setOptions` 注册 YAML 断言定义；`beforeEach` 里 `tracetest.capture(page, info)` 把 `traceparent` 注入页面 meta，前端 OTel SDK 接续传播。
- YAML 断言直接作用于 span：`selector: span[tracetest.span.type="http"]` + `assertions: attr:http.status_code = 200`；数据库 span 可断言 `attr:tracetest.span.duration < 2s`。
- `afterAll` 调 `tracetest.summary()`：后端断言失败可反向让 Playwright 退出码失败。
- 天然覆盖异步流程（如 import 任务）：异步 worker 的 span 也在同一 trace 下被断言。

### 前端插桩前提
- 浏览器侧需 OTel Web SDK（document-load / fetch / xhr instrumentation）或等效注入，否则 trace 只有"测试 span + 后端 span"两段，前端点击到请求的链路断档。
- OTel 社区已在讨论标准化 Playwright 会话关联 hooks（opentelemetry-js issue #6723），方向是 stateful/agent 驱动 e2e 的一等公民 trace 关联。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **step 即 span**：用 `test.step('填写表单')` 对齐 span 边界，与 T02 原子→任务→场景三层同构；失败定位精确到步骤 + 该步骤触发的后端调用。
- **流程级里程碑断言升级**：除 UI 可见性断言外，给关键流程加"本流程全部 HTTP span = 200 / DB span < 阈值"的 trace 断言——呼应 T11 双层断言（里程碑定位 + 终态判定），把"终态"从 UI 扩展到系统真实行为。
- **异步链路可测**：提交后后台任务（导入/导出/审批）的完成判据从"轮询 UI"变为"断言异步 worker span 成功"，消除轮询 flaky（接 T07 归因体系：新增"后端慢/错"一等归因维度）。
- **失败 triage 闭环**：UI 超时 → 取 annotation 中的 trace ID → 瀑布图直接指出慢/错 span 所在服务与查询，triage 从小时级降到分钟级。
- **成本门控**：`retain-on-failure` 只留存失败测试的 trace 与截图，全量跑套件时遥测成本可控。

## 4. token 效率要点

- trace 是结构化数据：喂 AI 排障时只需贴失败 trace 的异常 span 子树（服务名/属性/耗时），而非整段 DOM 快照 + 散乱日志，上下文小一个量级。
- trace ID annotation 让 AI agent 可按需向 Tempo/Jaeger API 拉取详情，实现"索引式"上下文（与 T06 索引化清单同源思想）。
- span 断言用声明式 YAML 表达后端期望，替代命令式轮询/日志 grep 代码，用例更短、AI 生成更稳。
- retain-on-failure 避免全量 trace 存储与传输开销。

## 5. 可复用清单

- 配置骨架 A：`reporter: [["playwright-opentelemetry/reporter"]]` + `use.playwrightOpentelemetry.otlpEndpoint` + `import { test } from "playwright-opentelemetry/fixture"`；`propagateTraceHeaders` 保持默认 true。
- 配置骨架 B：`Tracetest({apiToken})` → `setOptions({[测试名]: {definition}})` → `beforeEach: tracetest.capture(page, info)` → `afterAll: tracetest.summary()`。
- 断言模版：`span[tracetest.span.type="http"] → attr:http.status_code = 200`；`span[tracetest.span.type="database"] → attr:tracetest.span.duration < 阈值`。
- 前置检查表：后端服务已 OTel 插桩；前端已接入 OTel Web SDK；测试遥测与应用遥测同一 backend；CI 注入 OTLP endpoint/headers 环境变量。
- 工具：playwright-opentelemetry（reporter/fixture/trace-viewer/trace-api）、@tracetest/playwright、Jaeger/Grafana Tempo/Honeycomb。

## 6. 参考来源

- https://docs.tracetest.io/tools-and-integrations/playwright （Tracetest × Playwright trace-based 断言全流程）
- https://github.com/endformdev/playwright-opentelemetry （reporter + fixture，propagateTraceHeaders / trace zip / annotation）
- https://montelli.dev/en/blog/verificare/testing/02-opentelemetry-trace-correlation/ （问题定义案例：微服务 checkout 黑盒，搜索摘要）
