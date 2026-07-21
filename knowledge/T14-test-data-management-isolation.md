# T14 · e2e 测试数据管理与环境隔离（fixtures / 并行 / 确定性种子数据）

## 一句话结论

测试数据隔离的正确姿势是：**用 fixture 声明"每个测试需要什么数据"，用 workerIndex 派生确定性的隔离命名空间**，让并行执行零共享、可重放、可定位。

## 核心方法（要点式）

- **fixture 即数据契约**：Playwright fixture 把 setup/teardown 封装在同一处、按需惰性执行、可组合；测试只声明依赖，runner 负责装配与拆除（优于 beforeEach/afterEach 隐式全局状态）。
- **两级作用域**：
  - `scope: 'test'`（默认）：每测试重建，天然隔离，适合页面对象、小数据集。
  - `scope: 'worker'`：每 worker 进程一次，适合昂贵资源（建账号、起服务、导基础库）。
- **并行隔离三件套**：
  1. `workerInfo.workerIndex`（从 1 开始）作为唯一命名空间后缀：用户名 `user-${workerIndex}`、DB schema、存储 bucket 前缀；
  2. worker 进程崩溃/失败后自动重启（`workerIndex` 递增、`parallelIndex` 不变）→ 数据名只用 `parallelIndex` 或 worker 级 fixture 保证重试幂等；
  3. 环境变量 `TEST_WORKER_INDEX` / `TEST_PARALLEL_INDEX` 可供外部脚本（种子脚本、清理脚本）对齐同一命名空间。
- **确定性种子数据**：
  - 种子 = f(workerIndex, testId) 的纯函数生成（用户名、金额、文案带可检索唯一后缀），不依赖执行顺序与时间随机；
  - 每 worker 一名独立用户 + 该用户私有数据，worker 内测试串行复用，跨 worker 零冲突；
  - teardown 用 API 直删（`deleteUserFromTestDatabase`），不走 UI，快且稳。
- **并行度控制**：`workers`（CI 上收敛）、`fullyParallel`、`describe.configure({mode:'serial'|'parallel'})`、`--shard=n/m` 多机分片、`maxFailures` 快速止损。
- **自动 fixture（`auto: true`）**：失败时自动挂日志/快照附件；`box: true` 隐藏噪音 fixture 步骤，保持报告可读。
- **执行顺序可推导**：依赖 fixture 先建后拆；test 级随测试拆除，worker 级随进程拆除 —— 数据生命周期可静态推理，无"幽灵数据"。

## 对"按序操作 UI 控件的核心流程测试"的落地启示

- 核心流程用例（登录→搜索→下单→断言）要**数据先行**：fixture 先备好"该流程需要的账号/商品/库存"，流程步骤只做 UI 操作与断言，不在用例内临时造数。
- 多步骤断言依赖**确定数据**：种子函数保证"输入 X 必见 Y"，断言写精确值而非模糊匹配，失败定位一步到位。
- 并行跑核心流程回归时，workerIndex 命名空间让 10 条流程并发跑互不踩库；某流程失败重试仍在干净命名空间重放。
- serial 模式仅用于真正强依赖的步骤链（共享 page 的拆分步骤），默认应让每步可独立重跑。
- 环境隔离 + 数据隔离 = flaky 减半：页面 context 隔离（Playwright 默认）+ 数据命名空间隔离（本方案）。

## token 效率要点

- 本主题为工程机制，无 LLM 交互成本；若用 AI 生成/修复用例，把 fixture 契约（数据前置条件清单）作为 prompt 上下文，比贴整个 setup 代码省 token。
- 失败报告里 `box: true` + 自动附件机制 → 喂给 AI 的失败上下文只含关键步骤，降低诊断 token。

## 可复用清单

- **模式**：worker 级账号 fixture（`user-${workerIndex}` + API 建号 + API 删号）。
- **模式**：种子函数 `seed(workerIndex, scenario)` 返回确定数据集；断言引用其返回值。
- **模式**：`auto: true` 附件 fixture（失败自动存日志/trace 链接）。
- **配置**：`workers: process.env.CI ? 2 : undefined`、`maxFailures: process.env.CI ? 10 : undefined`。
- **配置**：`--shard=1/3` 多机分片；`test.describe.configure({mode:'serial'})` 仅用于强依赖链。
- **API**：`test.extend`、`mergeTests`（多模块 fixture 合并）、`testInfo.workerIndex`、`testInfo.outputPath`。
- **反模式**：测试间共享可变全局数据；用 UI 流程造数/删数；beforeEach 堆隐式状态。

## 参考来源

- https://playwright.dev/docs/test-fixtures（fixtures 机制、作用域、自动/box、执行顺序）
- https://playwright.dev/docs/test-parallel（worker 进程模型、workerIndex 数据隔离、分片、fail-fast）
- （种子数据第三方博客两次 404，未采用；核心结论由官方文档充分支撑）
