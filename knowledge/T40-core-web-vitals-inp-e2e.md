# T40 · Core Web Vitals / INP 性能 e2e 监控

## 1. 一句话结论

把 `web-vitals`（attribution build）经 `addInitScript` 注入被测页、按测试步骤采集 INP/LCP/CLS 并在步骤断言旁挂性能预算断言，再以 Lighthouse user-flow 三模式（navigation/timespan/snapshot）做周期性深度审计——核心流程的每一步既有功能断言也有性能金丝雀门禁。

## 2. 核心方法（要点式）

### 指标机制（采集前必须懂）
- **INP**（替代 FID）：观察 click/tap/keypress 三类交互；一次交互=同一手势的事件组（pointerdown/up、click…），取组内最长 duration。延迟三段式：**input delay**（等主线程空闲）+ **processing duration**（事件回调执行）+ **presentation delay**（到下一帧呈现）。
- 页面 INP = 全生命周期交互的最差值（每 50 个交互丢弃 1 个最高，近似 p98）；阈值 **≤200ms good / >500ms poor**（p75 口径）。Event Timing API 默认只报 ≥104ms 的 entry，web-vitals 初始化后用 `durationThreshold:40`。
- **CLS**：会话窗口累计——窗口 ≤5s、相邻 shift 间隔 ≤1s，取最大窗口值；阈值 **0.1 / 0.25**。SPA 路由切换期的 shift 全计入。
- **LCP sub-parts 时序链**：`LCP = TTFB + resourceLoadDelay + resourceLoadDuration + elementRenderDelay`；阈值 **2500 / 4000ms**。attribution build 直接给四段值 + `target` 选择器，可定位瓶颈在网络还是渲染。

### 采集：web-vitals 库
- standard build（~2K）出值；**attribution build**（+1.5K）出归因：`attribution.interactionTarget`（INP）、`largestShiftTarget/largestShiftTime/largestShiftValue`（CLS）、`target`+sub-parts（LCP）——e2e 归因定位必用。
- `PerformanceObserver` `buffered` 标志 ⇒ 可 defer 加载不丢早期 entry；阈值常量 `INPThresholds=[200,500]`、`LCPThresholds=[2500,4000]`、`CLSThresholds=[0.1,0.25]` 可直接引作预算。
- 回调时机：指标在 `visibilitychange→hidden` / unload 才上报（INP/CLS 可能多次回调，用 `id`+`delta` 去重）；`reportAllChanges:true` 适合调试不适合生产。e2e 里页面不关闭 ⇒ **必须主动 flush**（见 §3）。
- 每页只调一次 `onINP/onCLS/onLCP`（重复注册会泄漏 PerformanceObserver）。

### 审计：Lighthouse user-flow 三模式
| 模式 | 给什么 | 不给什么 | 适用 |
|------|--------|----------|------|
| navigation | 全部指标+性能分+PWA/a11y | 表单提交/SPA 过渡 | 硬导航、落地页 |
| timespan | 区间内 CLS/JS 耗时/网络 | 分数、LCP 等瞬时指标、a11y | 一段按序交互、SPA 过渡 |
| snapshot | 当前 DOM 态 a11y/最佳实践 | 任何性能指标/分数 | 深层交互后的页面态 |
- Node API：`startFlow(page)` → `flow.navigate(url|cb)` / `flow.startTimespan()…endTimespan()` / `flow.snapshot()` → `generateReport()` + `createFlowResult()`（JSON 供门禁解析）。
- 铁律：每步窄焦点；**endTimespan 前必须等交互真正完成**（`waitForSelector/waitForFunction/waitForResponse`），否则采集到半截渲染。

### 性能金丝雀门禁
- lab 数据做**相对回归**（同环境对比基线），field/RUM 数据做**绝对达标**（p75 对阈值）；两者不可互换。
- CI 门禁：预算表（每步骤/每页面）+ 多轮取中位数抗抖动 + 固定 CPU 节流倍数；超标即 fail 并附 attribution target。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

- **步骤级归因**：任务流（点击→输入→选择→断言）每步打点写入 `window.__step`；INP 回调带 `interactionTarget` + 时间戳，事后按时间窗归到步骤 ⇒ 报告直接显示"第 3 步提交按钮交互 480ms 超预算"，失败定位零成本。
- **采集器注入骨架**（Playwright）：
  ```js
  await context.addInitScript(() => {
    window.__vitals = [];
    import('web-vitals/attribution').then(({onINP, onCLS, onLCP}) => {
      onINP(m => window.__vitals.push({step: window.__step, ...pick(m)}), {reportAllChanges: true});
      onCLS(m => window.__vitals.push(m), {reportAllChanges: true});
      onLCP(m => window.__vitals.push(m));
    });
  });
  // 每步: await page.evaluate(s => window.__step = s, stepName)
  // 结束: const v = await page.evaluate(() => window.__vitals)  ← 主动 flush，绕过 sendBeacon
  ```
- **断言组合**：功能断言（控件态）与性能预算断言（该步交互 <200ms）并列写在同一步；性能断言默认 warn-only，金丝雀套件才 fail-hard。
- **SPA 路由切换**：用 timespan 包裹"点链接→等目标就绪"，断言区间 CLS ≤0.1 与主线程长任务数；navigation 模式无法覆盖此场景。
- **别把测试等待算进指标**：先在控件上等到 actionability 再触发交互，否则 input delay 被测试脚本自身放大，产生假性超标。
- **LCP sub-parts 排查链**：超标时看四段占比——TTFB 高→后端/CDN；loadDelay 高→发现晚（预加载缺失）；loadDuration 高→资源过大；renderDelay 高→主线程阻塞/字体。

## 4. token 效率要点

- 3 页官方文档（INP 概念 + user-flow API + web-vitals README）覆盖全部机制与 API，无需读源码；阈值与 attribution 字段以 README 为准，概念页只取"三段式延迟/窗口规则"。
- 笔记沉淀三件套：阈值表、三模式选择矩阵、注入骨架——复用时不必再 fetch。

## 5. 可复用清单

- 库：`web-vitals` / `web-vitals/attribution`；`lighthouse`（`startFlow`、`desktopConfig`）；Puppeteer 或 Playwright 驱动。
- 模式：addInitScript 采集 → `window.__vitals` 队列 → evaluate flush → 步骤归因 → 预算断言。
- 骨架：§3 注入代码 + `flow.navigate/startTimespan/snapshot` 三模式组合 flow。
- 阈值表：INP 200/500ms；LCP 2500/4000ms；CLS 0.1/0.25；web-vitals durationThreshold 默认 40ms。
- 门禁：预算 JSON 表 + 中位数多轮 + attribution target 进失败报告。

## 6. 参考来源

- https://web.dev/articles/inp （INP 定义、三段式延迟、阈值、API 差异）
- https://github.com/GoogleChrome/lighthouse/blob/main/docs/user-flows.md （三模式与 startFlow API、timespan 铁律）
- https://github.com/GoogleChrome/web-vitals （standard/attribution build、回调时机、阈值常量、attribution 字段）
