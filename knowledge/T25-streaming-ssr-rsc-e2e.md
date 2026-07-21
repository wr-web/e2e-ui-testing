# T25 · Streaming SSR / RSC / Suspense 边界 e2e

## 1. 一句话结论
流式 SSR 的 e2e 断言单元是 Suspense 边界而非整页：用"fallback 出现 → 内容替换 → fallback 消失/可交互"三段式里程碑 + 终态断言覆盖 out-of-order streaming，并规避"流式后状态码恒 200"与 React 19.2 reveal 批处理（300ms 窗口）两大陷阱。

## 2. 核心方法（要点式）
- 流式渲染模型：shell（所有 Suspense 边界之外的部分）先行返回；各边界数据就绪后流式补发 HTML chunk + 内联 `<script>` 就地替换 fallback。React 19.2 起 reveal 有 300ms 批处理窗口：窗口内就绪的多个边界**合并 reveal**。
- 嵌套 Suspense = 声明式加载序列；边界是 reveal 最小单元（整棵子树同现同隐，外层先于内层）。
- 状态码陷阱：streaming 一旦开始 headers 已发出，状态码恒为 200；错误只能在流内表达（Next.js 流式 404 注入 `<meta name="robots" content="noindex">`，redirect/notFound 同理）。
- 就绪信号分层：HTML 可见（流式即可达，无需 JS）≠ 可交互（Selective Hydration 完成后才有事件响应）。
- 服务端容错：`signal` abort/超时后服务端放弃，flush 剩余 fallback 为 HTML，客户端重试渲染；边界内错误触发 onError 但不阻断整页。
- Next.js `loading.js` 自动把 page 包进 Suspense；fallback 被 prefetch、共享 layout 保持可交互、导航可中断。
- 爬虫模式：`await stream.allReady` 输出完整 HTML（无渐进加载），与普通访客是两条渲染路径。
- 浏览器限制：部分浏览器（WebKit）缓冲 <1024 字节的流式响应，小 chunk 看不到渐进效果。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示
1. 每个 Suspense fallback 加稳定定位锚（data-testid / role），断言三段式：fallback 曾出现 → 业务内容可见 → fallback 消失；后续按序操作步骤一律以"内容态"为前置条件，绝不在 fallback 态上操作。
2. 不断言 reveal 的精确次序：300ms 批窗口内边界会合并 reveal，只断言**相对约束**（外层先于内层）与终态 DOM；用 web-first 断言 auto-retry 消抖，杜绝固定 sleep。
3. 可交互断言显式化：流式页中控件 visible ≠ hydrated，立即 click 可能命中无事件的 DOM；关键操作前等 hydration 完成信号（就绪标记 / actionability+retry 兜底），或让点击本身走 Playwright actionability 自动等待。
4. 状态断言移入流内：不 assert `response.status`；404/redirect 场景断言流内 meta（noindex）或客户端跳转后的最终 URL。
5. 确定性乱序制造：`page.route` 拦截各边界数据接口并设不同延迟，验证 out-of-order streaming——边界按数据就绪序而非 DOM 序 reveal，且互不阻塞。
6. 中断与 replay：用 `route.abort()` / 服务端超时模拟流中断，断言服务端放弃后客户端重试渲染成功、表单与 Server Action 状态正确（AbortSignal → flush fallback → client retry）。
7. 双 UA 路径：crawler UA 验证 allReady 完整 HTML；普通 UA 验证渐进加载，两类用例分离。
8. 体量细节：验证流式行为时保证响应 chunk >1024 字节，避免浏览器缓冲造成"假未流式"误判。

## 4. token 效率要点
- 三段式断言全部基于 role/testid + web-first 断言，不截图、不 dump DOM；单边界 3 行断言，封装为可复用 helper。
- 只断言里程碑与终态，省略中间态轮询与日志；trace/video retain-on-failure，不为流式中间态留快照。
- 本迭代仅 3 个官方文档页面（react.dev ×2 + nextjs.org ×1），零泛读零 clone。

## 5. 可复用清单（工具 / 模式 / 代码骨架）
- 工具：Playwright `page.route`（延迟 / abort 数据接口）、`expect(locator).toBeVisible()/toBeHidden()`、`expect.poll`（顺序约束断言）、`page.waitForResponse`。
- 模式：Suspense 三段式断言 helper；fallback 统一命名 `<feature>-fallback`；流内错误断言（meta noindex / 最终 URL）；双 UA 用例对。
- 代码骨架（延迟造乱序 + 三段式）：
```ts
await page.route('**/api/slow-section', async r => {
  await new Promise(res => setTimeout(res, 2000));
  await r.continue();
});
await page.goto('/dashboard');
// 里程碑1：慢边界 fallback 先出现
await expect(page.getByTestId('slow-section-fallback')).toBeVisible();
// 快边界先就绪（out-of-order 验证，不断言绝对时序）
await expect(page.getByTestId('fast-section-content')).toBeVisible();
// 里程碑2/3：慢边界内容替换、fallback 消失
await expect(page.getByTestId('slow-section-content')).toBeVisible();
await expect(page.getByTestId('slow-section-fallback')).toBeHidden();
// 之后才进入按序操作主流程（点击/输入/断言）
```

## 6. 参考来源
- https://react.dev/reference/react/Suspense （边界语义、300ms reveal 批窗、Transition 防已揭示内容回隐）
- https://react.dev/reference/react-dom/server/renderToReadableStream （shell / allReady / abort / 状态码 tradeoff / 边界外错误恢复）
- https://nextjs.org/docs/app/api-reference/file-conventions/loading （loading.js 自动 Suspense、流式 404 noindex、1024B 浏览器缓冲）
