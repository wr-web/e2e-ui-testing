# T17 · API mocking 分层契约：Playwright route + MSW + Pact

## 1. 一句话结论

用"三层防御"隔离不稳定后端：Playwright route 做 e2e 级外科手术式拦截、MSW 做可跨环境（Node/浏览器）复用的进程级 mock、Pact 用消费者驱动契约保证 mock 与真实 API 永不漂移——e2e 只在最关键链路打真后端，其余全部 mock 化。

## 2. 核心方法（要点式）

### 层 1：Playwright route interception（e2e 进程内，最贴近真实浏览器）
- `page.route('*/**/api/v1/fruits', route => route.fulfill({ json }))`：拦截 XHR/fetch，零网络出栈。
- **响应补丁模式**：`route.fetch()` 打真 API → 改 JSON → `route.fulfill({ response, json })`，兼顾真实性与可控性（适合"大部分字段要真、少数字段要造"的场景）。
- **HAR 录制回放**：`page.routeFromHAR('./hars/x.har', { url, update })`；`update: true` 录制并落盘（可手工编辑 JSON 后提交仓库），`update: false` 纯回放。POST 严格匹配 payload，多匹配时取 header 匹配最多者。
- **WebSocket mock**：`page.routeWebSocket()` 可全 mock 或 `connectToServer()` 中转改包。
- CLI 录 HAR：`npx playwright open --save-har=x.har --save-har-glob="**/api/**" <url>`。

### 层 2：MSW（Mock Service Worker，进程级，跨工具复用）
- handler 定义与运行环境解耦：`http.get(url, resolver) => HttpResponse.json(...)`；同一套 handlers 可喂给 `setupServer`（Node/Vitest）与 `setupWorker`（浏览器 Service Worker）。
- 生命周期模板：`beforeAll(listen)` / `afterEach(resetHandlers)` / `afterAll(close)`；单测内用 `server.use()` 做场景覆盖（network behavior overrides）。
- 支持 HTTP / GraphQL / WebSocket / SSE；支持错误响应、网络错误、延迟、流式、响应补丁。
- 官方最佳实践：**避免在 mock 里断言请求**（avoid request assertions）——mock 只负责行为，断言留在 UI 层，否则测试脆。

### 层 3：Pact 消费者驱动契约（防 mock 漂移）
- 契约在消费者测试执行时生成（code-first，"contract by example"），只覆盖消费者真实用到的交互 → provider 未被消费的行为可自由演进。
- consumer 测试对 Pact mock server 断言 → 生成 pact 文件 → 发布到 Broker → provider 侧回放验证。
- 与 schema（OpenAPI）互补：schema 描述所有可能状态，Pact 用具体请求/响应对验证"实际用到的协作方式"。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **核心流程分级**：P0 主链路（如登录→下单→支付）用真后端或"打真+补丁"模式保证可信；旁路接口（推荐、广告、埋点、风控）一律 route/MSW mock 掉，消除 flaky 源头。
- **每步断言的前置状态用 mock 精确构造**：多控件按序操作常卡在"第 3 步需要特定数据状态"。用 route 拦截列表接口返回构造好的中间态，比在 UI 上一步步铺垫数据省 token 且稳定。
- **错误路径覆盖**：route.fulfill 返回 4xx/5xx/空数组/慢响应（MSW `delay`），断言 UI 的 loading/empty/error 态——无需污染真实后端。
- **WebSocket/SSE 流程**：消息驱动的 UI（通知、进度条）用 `routeWebSocket`/MSW ws 按脚本推送，把异步流程变成确定性序列。
- **契约防退化**：mock 数据与后端字段漂移是隐性炸弹；对核心 API 建 Pact，CI 中 provider 验证失败即拦截，保证"mock 永远像真的"。

## 4. token 效率要点

- 优先 `route.fulfill({ json })` 内联小 JSON，而非维护庞大 fixture 文件；AI 生成用例时只看 handler 片段即可。
- HAR 只录 `--save-har-glob="**/api/**"` 目标域，避免全量流量噪音；手工裁剪后入库。
- MSW handlers 按域分文件、默认 happy path，单测 `server.use()` 局部覆盖——AI 读测试时上下文最小。
- 契约测试只生成"用到的交互"，天然抑制用例膨胀。

## 5. 可复用清单

- 工具：Playwright `page.route` / `routeFromHAR` / `routeWebSocket`；MSW 2.x（`http`/`HttpResponse`/`setupServer`）；Pact + Pact Broker。
- 模式：三层防御（e2e route → 组件/集成 MSW → 契约 Pact）；响应补丁（fetch-modify-fulfill）；HAR 录-剪-回放；`server.use()` 场景覆盖。
- 骨架：
  ```ts
  // Playwright：拦截+补丁
  await page.route('*/**/api/orders', async r => {
    const resp = await r.fetch(); const j = await resp.json();
    j.push({ id: 't-1', status: 'PAID' });
    await r.fulfill({ response: resp, json: j });
  });
  // MSW：共享 handler + 单测覆盖
  export const handlers = [http.get('/api/user', () => HttpResponse.json({ id: 'u1' }))];
  test('error state', async () => {
    server.use(http.get('/api/user', () => new HttpResponse(null, { status: 500 })));
  });
  ```

## 6. 参考来源

- https://playwright.dev/docs/mock （route / HAR / WebSocket mock）
- https://mswjs.io/docs/quick-start + Best practices（handlers、setupServer、avoid request assertions）
- https://docs.pact.io/ （消费者驱动契约、contract by example）
