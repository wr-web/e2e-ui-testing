# T07 · flaky 治理：等待策略、重试机制、稳定性度量与隔离

## 1. 一句话结论

flaky 治理 = 源头预防（auto-wait + 隔离 + hermetic 环境）为主，重试（retry）为兜底且必须度量——"flaky"结果要单独统计而非被重试掩盖，否则信号失真、拖垮整条流水线。

## 2. 核心方法（要点式）

### 等待策略（Playwright 官方机制）
- **actionability 自动等待**：动作前自动轮询检查，直到超时抛 `TimeoutError`。click/check/tap 检查 4 项：Visible / Stable / Receives Events / Enabled；fill 检查 Visible / Enabled / Editable。
  - Visible：非空 bounding box 且无 `visibility:hidden`（`opacity:0` 仍算可见）。
  - Stable：连续两个 animation frame bounding box 不变（抗动画抖动）。
  - Receives Events：动作点是 hit target（抗遮挡/浮层）。
- **auto-retrying 断言（web-first）**：`toBeVisible/toHaveText/toHaveURL...` 内置轮询重试到满足或超时——断言层面消抖，禁止手写 `sleep`。
- `force: true` 可跳过非必要检查（如绕过遮挡），属于逃生舱而非常态。

### 重试机制（Playwright Test）
- `retries: N` 配置（全局/CLI `--retries`/`test.describe.configure({retries})` 分组级）。
- 结果三分类：**passed**（首次通过）/ **flaky**（首次失败、重试通过）/ **failed**（全部失败）——flaky 是显式类别，可统计、可报警。
- worker 隔离：任一测试失败即丢弃整个 worker 进程+浏览器，新 worker 从重试该测试开始——失败不污染后续。
- `testInfo.retry` 运行时感知：重试前可清理服务端状态（清缓存/重置数据）。
- `test.describe.serial()`：有依赖的按序用例组，整体重试（同 worker 顺序重跑整组）；但官方明确建议**优先让用例可独立重试**。

### flaky 来源分类（Google Testing Blog）
四层归因框架，作为 triage 清单：
1. **测试自身**：初始化/清理不当、测试数据/系统状态假设错误（如系统时间）、依赖时序、依赖执行顺序。
2. **测试框架**：资源不足、调度冲突。
3. **SUT 及其依赖服务**：竞态、未初始化变量、响应慢/无响应、内存泄漏、资源超配、SUT 演进快于测试。
4. **OS/硬件**：网络不稳、磁盘错误、无关任务抢占资源。
- **hermetic 环境**（自包含、无外部生产依赖）显著降低 flaky。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

- **每步操作都走 actionability**：按序点击/输入时绝不 `waitForTimeout` 硬编码；输入类控件（fill）天然等 Editable，选择类（selectOption）等 Enabled，让框架消抖。
- **每步后接 auto-retrying 断言**：操作第 N 步后断言第 N 步结果（文本/URL/状态），断言自身轮询，天然吸收过渡动画延迟。
- **按序流程的用例粒度**：核心流程拆成独立可重试用例 > serial 大用例；必须 serial 时组内整体重试，并配 `beforeAll/afterAll` 保证幂等。
- **重试前清状态**：利用 `testInfo.retry` 钩子，在重试核心流程前重置服务端数据，避免"上一次半路状态"导致重试必败。
- **flaky 不吞掉**：CI 报告单独透出 flaky 列表+频次，超阈值（如近 7 天 flaky≥3 次）降级为 quarantine 并建单修复；用四层归因框架定位（先查测试自身时序/状态假设，再查 SUT 竞态，最后环境）。
- **隔离优先**：每用例独立 browser context；多流程并行时避免共享账号/数据冲突（调度冲突是框架层典型 flaky 源）。

## 4. token 效率要点

- 优先用框架内置 auto-wait/auto-retry 断言，**零额外代码**消除大部分时序 flaky——比事后 AI 诊断重跑省 token 几个数量级。
- flaky 三分类+quarantine 是**信号机制**：让"真失败"与"抖动"分流，AI/人工只分析真失败 trace，不为噪声烧 token。
- 四层归因清单是低成本 triage 提示词骨架：喂给 AI 诊断时按"测试/框架/SUT/环境"四分，缩小排查面。

## 5. 可复用清单

- 工具：Playwright `retries` + `test.describe.serial` + `testInfo.retry`；Playwright reporter 输出 flaky 分类。
- 模式：操作后必接 auto-retrying 断言；重试前清服务端状态；quarantine 阈值降级。
- 代码骨架：
  ```ts
  // playwright.config.ts: retries: process.env.CI ? 2 : 0
  test('core flow', async ({ page }, testInfo) => {
    if (testInfo.retry) await resetServerState();   // 重试幂等化
    await page.getByRole('button', { name: 'Next' }).click(); // actionability 自动等
    await expect(page).toHaveURL(/step-2/);          // auto-retry 断言消抖
  });
  ```
- triage 清单：测试自身（init/cleanup、时序、顺序依赖）→ 框架（资源、调度）→ SUT（竞态、慢响应）→ 环境（网络、磁盘）。

## 6. 参考来源

- https://playwright.dev/docs/test-retries （retries/flaky 分类/worker 隔离/serial/testInfo.retry）
- https://playwright.dev/docs/actionability （auto-wait 检查矩阵/auto-retrying 断言/force）
- https://testing.googleblog.com/2020/12/test-flakiness-one-of-main-challenges.html （flaky 四层归因、hermetic 环境）
