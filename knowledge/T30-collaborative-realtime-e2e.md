# T30 实时协作应用 e2e（CRDT/WebSocket）

## 1. 一句话结论
多 context 扮演并发用户 + `page.routeWebSocket` 拦截/注入消息 + CRDT「交换状态向量收敛即相等」做最终一致性断言，可把协作编辑的不可控并发变成确定性、可断言的测试。

## 2. 核心方法（要点式）

### 多用户编排
- Playwright 单测试内建多个 `browser.newContext()`（等价隐身 profile，廉价、完全隔离），每 context 一 page 代表一个用户；官方明确该模式用于 chat 类多用户场景。
- 每 context 用各自 `storageState` 加载不同登录态；文档/房间 ID 用 `testInfo.workerIndex`+随机后缀命名空间化（呼应 T14）。
- 动作交错用「主控脚本」按序驱动：A 输入 → 断言 B 可见 → B 回复，不用 sleep，靠对端 web-first 断言（`expect(pageB.getByText(...)).toBeVisible()`）天然等待同步完成。
- 真并发冲突才用 `Promise.all([typeA, typeB])` 同时打键；普通顺序操作用串行即可，减少非确定性。

### WebSocket 截获与注入（Playwright `page.routeWebSocket`）
- 全 mock 模式：拦截 `wss://.../ws` 后不连真服务器，`ws.onMessage` 里按脚本回包 → 无后端依赖的纯前端协作 UI 测试。
- 中间人模式：`const server = ws.connectToServer()`，消息转发前可改写/丢弃/延迟：
  - **丢弃** = 模拟丢包/断线，验证重连与待同步队列；
  - **延迟**（`await new Promise(r=>setTimeout(r,ms))` 后再 `server.send`）= 造乱序/高延迟，验证 CRDT 收敛而非次序；
  - **改写** = 注入异常/冲突消息，验证错误处理。
- 只在需要「服务器真实语义」时用中间人；否则全 mock 更稳更快。
- SSE 无 routeWebSocket 等价物，仍用 `page.route` 对 HTTP 长连接 fulfill 分块流（呼应 T25 的 route 延迟造乱序）。

### CRDT 最终一致性断言（Yjs 文档更新 API）
- Yjs update **commutative/associative/idempotent**：任意次序、重复应用都收敛 → 断言「状态相等」而非「消息序列相等」，这是协作测试的核心反 flaky 原则。
- 页面内暴露 `window.__ydoc`（测试构建旗标注入），断言收敛：
  1. 各端 `Y.encodeStateVector(doc)` 互换，diff 为空 ⇒ 已收敛；
  2. 或 `Y.encodeStateAsUpdate` 全量状态逐字节相等；
  3. 上层再补一条 UI 断言（两端文本/光标位置可见）闭环。
- 收敛等待用轮询断言：`expect.poll(() => pageA.evaluate(sv => ...))` 带超时，不写固定 sleep。
- 冲突覆盖用例：双端离线（context.setOffline）并行编辑 → 恢复在线 → 断言收敛 + 无重复/丢失字符；乱序注入同上。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示
- 协作场景的任务流编排 = 在 T02 三层结构上增加「角色维度」：原子动作带 `actor: pageA|pageB`，场景层按时间线交错两角色操作与交叉断言。
- 每步断言改成「双视角断言」：操作者本地立即断言 + 对端可见性断言（后者即隐式等待同步，一举两得）。
- 失败定位：routeWebSocket 处理器里记录消息流水（方向/类型/时间戳）挂到 `testInfo.attach`，失败时回放消息序列即可定位是哪一跳未达。
- 中继等待基元封装：`expectSynced(pageA, pageB, fn)` = 对端 UI 断言 + stateVector diff 为空，供场景层复用。
- 离线/重连作为标准负向步骤插入长流程中段，验证恢复后流程可续（断路/降级呼应 T31 前置能力）。

## 4. token 效率要点
- 全 mock WS 模式免起协作后端，本地 1 进程跑完，CI 成本最低；中间人模式只留给少量集成用例。
- 断言收敛用 stateVector（几十字节），不 dump 全文快照比 diff；消息流水仅失败时 attach，常态不落盘。
- 协作用例天然多 page，trace/video 只开 `retain-on-failure`，避免双倍录屏开销。
- 用例矩阵裁剪：顺序操作全覆盖、真并发只保留「同段落并发输入」「离线并行编辑」两个高价值冲突场景。

## 5. 可复用清单（工具 / 模式 / 代码骨架）
- 工具：Playwright `routeWebSocket` / `browser.newContext` / `expect.poll` / `context.setOffline`；Yjs `encodeStateVector`/`encodeStateAsUpdate`/`applyUpdate`；Automerge 同理（`A.save`/`A.load`/`A.getHeads`）。
- 模式：多 context 角色编排；WS 中间人故障注入；CRDT 状态向量收敛断言；双视角步骤断言。
- 骨架：
```ts
test('collab edit converges', async ({ browser }) => {
  const [ctxA, ctxB] = await Promise.all([browser.newContext(), browser.newContext()]);
  const [a, b] = [await ctxA.newPage(), await ctxB.newPage()];
  await ctxB.routeWebSocket(/\/ws/, ws => {          // 中间人：延迟 200ms 造乱序
    const server = ws.connectToServer();
    ws.onMessage(m => setTimeout(() => server.send(m), 200));
    server.onMessage(m => ws.send(m));
  });
  await a.goto(roomUrl); await b.goto(roomUrl);
  await a.getByRole('textbox').fill('hello');
  await expect(b.getByRole('textbox')).toHaveValue('hello');   // 对端断言=同步等待
  await expect.poll(() => a.evaluate(svEqual))                 // stateVector 收敛
    .toBe(true);
});
```

## 6. 参考来源
- https://playwright.dev/docs/mock （Mock WebSockets：routeWebSocket / connectToServer）
- https://playwright.dev/docs/browser-contexts （单测试多 context 多用户）
- https://docs.yjs.dev/api/document-updates （update 交换律/幂等、state vector 差量同步）
