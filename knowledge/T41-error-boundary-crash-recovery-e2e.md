# T41 · 错误边界与崩溃恢复 e2e

## 1. 一句话结论

用「React ErrorBoundary 分层断言 + pageerror/console/crash 三类浏览器事件织入 + 错误上报 SDK（Sentry Replay）采样与回放验证」三轨并行，把"崩溃"从不可测的黑盒变成可按序注入、按层断言、可按时间码回溯的一等测试公民。

## 2. 核心方法（要点式）

### 2.1 React 错误边界机制（react.dev）
- ErrorBoundary = `static getDerivedStateFromError`（纯函数，置降级 UI state）+ `componentDidCatch(error, info)`（副作用上报，`info.componentStack` 给组件树定位）。
- **dev/prod 行为差异（关键坑）**：dev 构建下被 boundary 捕获的错误仍会冒泡到 `window.onerror`/`window.addEventListener('error')`；prod 构建下不会。e2e 断言 window 级监听必须先确认被测包是 prod 构建，否则出现"双重捕获"假阳性。
- 函数组件无等价 API，统一用 `react-error-boundary` 包：提供 `fallbackRender`、`onError`、`resetErrorBoundary` 钩子，恰是 e2e 的可测锚点。
- 嵌套边界：错误被**最近的**祖先 boundary 捕获 → 多层嵌套时应"注入一次、逐层断言谁接住"。

### 2.2 浏览器侧事件织入（Playwright）
- `page.on('pageerror')`：未捕获异常（含未处理 promise rejection 的最终形态）；测试默认应注册收集器，用例结束统一 `expect(errors).toEqual([])` 做"零意外崩溃"门禁。
- `page.on('console', msg => msg.type() === 'error')`：React 会把被 boundary 捕获的错误打到 console.error（dev），可与 pageerror 区分"被接住"与"漏网"。
- `page.on('crash')`：渲染进程真崩溃（OOM/死循环），此时 locator 全失效，只能重建 page；需独立用例覆盖。
- 订阅模式：`page.on` 常驻收集 / `page.once` 一次性 / `waitForEvent` 竞时等待（先注册 promise 再触发动作，防丢事件）。
- 主动注入：`page.evaluate(() => { throw new Error('x') })` 验证未捕获路径；对 boundary 路径则通过 UI 操作触发组件内 throw（测试专用"故障注入"按钮/开关，见 §5）。

### 2.3 上报 SDK 回放验证（Sentry Session Replay）
- 测试环境配置：`replaysSessionSampleRate: 1.0`（全录）+ `replaysOnErrorSampleRate: 1.0`（错误前 60s 环形缓冲必传）。
- Error Linking：replay 运行期间页面报错自动与 replay 关联 → e2e 可在触发崩溃后轮询 Sentry API 断言"产生了带 replayId 的 issue"。
- Trace Linking：开启 tracing 后 replay 时间线挂 span → 把 e2e 测试步与 span 用 `Sentry.getCurrentScope().getSpan()` 的 traceId 关联，实现"测试步 ↔ 前端 span ↔ 回放时间码"三向对齐。
- e2e 拦截 SDK 传输更轻：`page.route('**/ingest.sentry.io/**')` 或拦截 envelope 端点，本地断言 payload 中的 `exception`/`replay` 类型与 tag，不必真连后端（确定性 + 零外网依赖）。

### 2.4 优雅降级 UI 就绪性
- fallback UI 本身要按"正常组件"标准测：可交互（重试按钮）、有 role/文案、布局不塌（CLS 归 0，衔接 T40）。
- 恢复流：fallback 上点"重试"→ `resetErrorBoundary` → 原组件重渲染成功；用例须覆盖"崩→降级→恢复→继续主流程"闭环。
- 数据兜底：降级态下的本地草稿/表单输入不应丢失（localStorage 快照断言）。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

- **把故障注入做成有序步骤中的一员**：主流程第 N 步后插入 `triggerFault(step)`，断言降级出现，恢复后从第 N+1 步继续，验证崩溃不打断任务流编排。
- **每步默认挂"崩溃探针"**：fixture 级注册 pageerror/console.error 收集，steps 结束时按步归因（哪一步引入了未捕获错误），失败定位直接到步。
- **边界层级 = 测试矩阵维度**：页面级（整页降级）、区块级（局部降级、其余区域仍可操作）、组件级；断言"接住层"符合预期，且未崩区域继续可交互（对非崩区控件继续点击/输入验证）。
- **重试语义区分**：控件操作失败（flaky，交给 retry）与页面崩溃（确定性失败，立即 fail 并附 replay/trace 链接）必须分流，避免 retry 掩盖真崩溃。
- **崩溃恢复后继续断言**：恢复不只看 UI 回来，还要重放该步的输入（表单值保留断言），保证"崩溃不丢用户进度"。

## 4. token 效率要点

- 事件收集器用数组累积、用例末一次性断言，而非每步 LLM 判读。
- Sentry 验证优先走 `page.route` 本地拦截 envelope（1 次路由断言），替代真实 API 轮询（多次请求 + 鉴权上下文）。
- 崩溃矩阵用 `test.describe` 参数化（层级 × 注入点），一份代码骨架产出 N 条用例。
- dev/prod 差异只需记住一条规则：window 级断言只在 prod 构建跑；不要为 dev 构建写双份用例。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 工具：`react-error-boundary`（fallbackRender/onError/reset 锚点）；Playwright `pageerror`/`console`/`crash` 事件；Sentry Replay（onError 采样 1.0）；`page.route` 拦截 sentry envelope。
- 模式：故障注入开关（`?__fault=step3` query 或 window.__fault flag，仅测试构建注入）；崩溃收集 fixture；「崩→降级→恢复→续跑」闭环剧本。
- 骨架（崩溃探针 fixture）：
  ```ts
  test.beforeEach(({ page }) => {
    const errs: Error[] = [];
    page.on('pageerror', e => errs.push(e));
    (page as any).__uncaught = errs;
  });
  test.afterEach(({ page }) =>
    expect((page as any).__uncaught, 'uncaught errors').toEqual([]));
  ```
- 骨架（本地断言 Sentry envelope）：
  ```ts
  const envelopes: any[] = [];
  await page.route('**/ingest.sentry.io/**', route => {
    envelopes.push(route.request().postDataJSON?.() ?? route.request().postData());
    route.fulfill({ status: 200, body: '{}' });
  });
  // …触发崩溃…
  await expect.poll(() => envelopes.some(e => String(e).includes('"exception"'))).toBe(true);
  ```
- 骨架（边界分层断言）：注入故障 → `expect(page.getByRole('alert')).toBeVisible()`（fallback）→ 断言兄弟区块 locator 仍 enabled → 点重试 → `expect(alert).toBeHidden()` 且主流程下一步可执行。

## 6. 参考来源

- React 组件 API / Error Boundary：https://react.dev/reference/react/Component#catching-rendering-errors-with-an-error-boundary
- Playwright Events（on/once/waitForEvent 订阅模式）：https://playwright.dev/docs/events
- Sentry Session Replay（采样、错误缓冲、Error/Trace Linking）：https://docs.sentry.io/platforms/javascript/session-replay/
- react-error-boundary：https://github.com/bvaughn/react-error-boundary
