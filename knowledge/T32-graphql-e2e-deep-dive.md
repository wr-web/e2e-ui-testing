# T32 · GraphQL e2e 深度：schema 驱动 / persisted queries / subscription / mock 抉择

## 1. 一句话结论

GraphQL 单端点特性使 e2e mock 从"按 URL 匹配"升级为"按 operationName 分派"：Playwright 一个 route 拦截 `/graphql` 解析 postData 分派响应，组件级用 Apollo MockedProvider 精确匹配 query+variables，APQ 用"哈希握手"两阶段协议可断言，subscription 走 routeWebSocket 模拟 graphql-ws 帧序列——四层各司其职，黄金链路才打真服务器。

## 2. 核心方法（要点式）

### 2.1 operation 级 mock（Playwright 网络层）
- GraphQL 全部走 `POST /graphql`，URL 无区分度 → 必须解析 body：`route.request().postDataJSON()` 取 `operationName / query / variables` 分派。
- 三种响应策略：`route.fulfill({json:{data}})` 全 mock；`route.fetch()` 透传后改 json 再 fulfill（补丁式，保真其余字段）；无 mock 时 fail-fast 返回 errors 防意外出网。
- HAR 回放对 GraphQL 不友好：POST payload 严格匹配，variables 稍变即 miss → 仅用于全录制场景，不做常规 mock。
- 未匹配 operation 默认应 `route.fulfill` 报错而非静默透传，避免测试依赖真实后端漂移。

### 2.2 组件级 mock（Apollo MockedProvider）
- `mocks[]` 每项 = `request{query, variables}` 精确匹配 + `result{data}`；**query 形状与 variables 必须完全一致**，否则报 "No more mocked responses"。
- 动态匹配：`variables` 可传谓词函数；传 `jest.fn()` 兼作调用断言。
- 状态矩阵：
  - loading：`delay: 30`（防 React 批掉 loading 态）；`delay: Infinity` 只测 loading；
  - network error：mock 顶层 `error: new Error(...)`；
  - GraphQL error（部分数据）：`result.errors: [new GraphQLError(...)]`，可与 `data` 共存。
- 复用控制：`maxUsageCount`（默认 1，`Infinity` 无限）。
- 缓存保真：app 若配 `possibleTypes/typePolicies`，MockedProvider 必须传同构 `InMemoryCache`，否则行为漂移。
- Suspense 组件：render 外包 `await act()`，否则挂起超时。

### 2.3 persisted queries（APQ）验证
- 协议两阶段：客户端发 `extensions.persistedQuery{version:1, sha256Hash}`（常走 GET）→ 未命中回 `PERSISTED_QUERY_NOT_FOUND` → 客户端补发 query+hash（POST）→ 服务端持久化 → 后续仅哈希即命中。
- hash = query 字符串的 SHA-256，确定性、客户端运行时生成，无构建步骤。
- CDN 链路：`useGETForHashedQueries: true` 使命中查询走 GET 可缓存；mutation 恒 POST；`@cacheControl(maxAge)` 指令使响应带 `Cache-Control`（取全体字段 min maxAge）。
- e2e 断言点：①命中请求 URL 无 `query` 参数、extensions 含 64 位 hex；②冷缓存（新服务/TTL 过期）自动回退补发且 UI 无感；③可缓存响应 `Cache-Control` 头正确。

### 2.4 subscription 生命周期（graphql-ws over WebSocket）
- 帧序列：`connection_init → connection_ack → subscribe → next* → complete / error`。
- Playwright `routeWebSocket` 两种模式：全 mock（不回连，按帧类型应答）；中间人（`connectToServer()` 转发+篡改/丢弃 next 帧）。
- 断言：握手时序、next 帧驱动 UI 增量更新、断线重连（server close 后客户端 re-init）、error 帧降级 UI。

### 2.5 mock vs 全链路抉择
| 层级 | 适用 | 风险 |
|------|------|------|
| Playwright operation mock | 边缘态/错误态/慢网络（fulfill 前 delay）、UI 主流程 | mock 与 schema 漂移 |
| MockedProvider（CT） | 组件四态矩阵（loading/success/netErr/gqlErr） | 不覆盖网络层 |
| 真服务器+种子数据 | 黄金链路、mutation 写流程、缓存规范化、APQ 冷启动 | 慢、数据维护成本 |
- 防漂移：mock 数据由 schema 生成/校验（codegen mock factory）；CI 定期真链路冒烟校准。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

- **每步断言绑 operation**：按序点击/输入触发的每个 GraphQL 请求都可在 route 回调里断言 operationName 顺序与 variables 内容——网络层给出"任务流是否按预期编排"的第二视角，与 UI 断言互补。
- **错误路径用例廉价化**：同一步骤把 mock 换成 `errors` 或 `delay`，即得降级/重试/超时用例，无需后端配合。
- **步骤间数据契约**：mutation 后用 `route.fetch()` 透传+补丁后续 query，保证"改完再读"流程数据自洽。
- **mock 注册表集中管理**：`{ operationName: data | fn(variables) }` 一处维护，测试按需 override，避免各用例内联大段假数据。

## 4. token 效率要点

- 单 route + 分派表：一段代码覆盖全部 operation，笔记/骨架可复用，AI 生成用例时只需写差异 mock。
- HAR `.zip` 录制一次全量流量做基线，后续只手工改少数 payload。
- 断言只取 UI 消费字段（部分匹配 `expect.objectContaining`），不贴整份 response。
- 组件四态矩阵复用同一 mock 改字段，避免四份样例。

## 5. 可复用清单

工具：Playwright `page.route` / `routeWebSocket` / `routeFromHAR`；Apollo `MockedProvider`（`@apollo/client/testing`）；`createPersistedQueryLink`；graphql-ws 协议帧。

模式骨架 A：operation 分派 mock
```ts
const registry: Record<string, any> = { GetDog: { data: { dog: {...} } } };
await page.route('**/graphql', async route => {
  const { operationName, variables } = route.request().postDataJSON();
  const mock = registry[operationName];
  if (!mock) return route.fulfill({ status: 500,
    json: { errors: [{ message: `unmocked: ${operationName}` }] } });
  return route.fulfill({ json: typeof mock === 'function' ? mock(variables) : mock });
});
```

模式骨架 B：APQ 命中断言
```ts
const req = await page.waitForRequest(r =>
  r.url().includes('/graphql') && r.method() === 'GET');
const ext = JSON.parse(new URL(req.url()).searchParams.get('extensions')!);
expect(ext.persistedQuery.sha256Hash).toMatch(/^[a-f0-9]{64}$/);
expect(new URL(req.url()).searchParams.get('query')).toBeNull();
```

模式骨架 C：subscription 全 mock
```ts
await page.routeWebSocket(/graphql/, ws => {
  ws.onMessage(raw => {
    const m = JSON.parse(raw as string);
    if (m.type === 'connection_init') ws.send(JSON.stringify({ type: 'connection_ack' }));
    if (m.type === 'subscribe') {
      ws.send(JSON.stringify({ id: m.id, type: 'next', payload: { data: {...} } }));
      ws.send(JSON.stringify({ id: m.id, type: 'complete' }));
    }
  });
});
```

检查清单：mock 命中日志、unmocked 报警、loading 态 delay、缓存配置同构、APQ 冷启动用例、订阅重连用例。

## 6. 参考来源

- Playwright Mock APIs：https://playwright.dev/docs/mock
- Apollo Client Testing（MockedProvider）：https://www.apollographql.com/docs/react/development-testing/testing
- Apollo Server APQ：https://www.apollographql.com/docs/apollo-server/performance/apq
- graphql-ws 协议（帧类型）：https://github.com/enisdenjo/graphql-ws（引申）
