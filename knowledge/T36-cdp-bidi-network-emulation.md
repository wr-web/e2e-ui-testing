# T36 · CDP/BiDi 深度网络模拟 e2e

## 1. 一句话结论

用 CDP `emulateNetworkConditionsByRule` + `overrideNetworkState`（或 BiDi `emulation.setNetworkConditions` + `network.addIntercept`）实现**按 URL 规则的可编程网络 profile**，配合 Service Worker 的激活等待/bypass 开关，即可确定性验证 5G/3G/离线、offline-first 回退与边缘 fallback 链路。

## 2. 核心方法

### CDP（Chromium 现状，注意新旧 API 更替）
- 旧 `Network.emulateNetworkConditions`（offline/latency/downloadThroughput/uploadThroughput，-1 关闭限速）**已废弃**。
- 新组合：`Network.emulateNetworkConditionsByRule`（experimental）—— `matchedNetworkConditions[]` 按 urlPattern 匹配，**首个命中生效**，空 pattern=全局规则；不改 navigator 状态；返回 ruleIds 会挂到 `requestWillBeSentExtraInfo` 便于归因。
- `Network.overrideNetworkState`（experimental）—— 单独改 `navigator.onLine` / `navigator.connection`（app 侧 UI 提示依赖它，必须和真实限速分开控制）。
- SW 三旋钮：`Network.setBypassServiceWorker(bypass)`（绕过 SW 直走网络）、`emulateNetworkConditionsByRule` 的 `emulateOfflineServiceWorker`（只对 SW 离线）、`Network.setCacheDisabled`（禁 HTTP 缓存，验证 SW Cache Storage 时区分缓存来源）。
- WebRTC 专属：旧 API 的 packetLoss/packetQueueLength/packetReordering。

### BiDi（跨浏览器标准）
- `emulation.setNetworkConditions`：标准网络状况仿真入口。
- `network.addIntercept`（阶段 beforeRequestSent/responseStarted/authRequired）+ `continueRequest/continueResponse/failRequest/provideResponse`：CDP-free 的可编程注入——延迟=挂起后定时 continue，降级=provideResponse 返回本地副本，故障=failRequest。
- `network.addDataCollector`/`getData`/`disownData`：响应体收集，生命周期显式管理防内存膨胀。
- `network.setCacheBehavior`：协议级缓存开关。

### Playwright 层（落地主力）
- `context.setOffline(true)` + `page.route()` 延迟/abort 已覆盖大部分场景；深度限速需 `page.context().newCDPSession(page)` 发 CDP 命令。
- SW 生命周期：`context.waitForEvent('serviceworker')` 拿 worker；激活等待用 `getRegistration()` + `controllerchange` 事件（就绪信号替代 sleep）。
- 归因：`response.fromServiceWorker()` 判别响应是否经 SW；SW 发出的请求 `request.serviceWorker()` 非空且 `request.frame()` 会抛；只有 SW-owned 请求可被 `context.route()` 路由。
- `serviceWorkers: 'block'` 全局禁 SW 提高基线测试可预测性；SW 专项用 `allow`。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

1. **offline-first 按序流程标准剧本**：在线登录 → 触发 SW 安装并等 `controllerchange`（就绪信号）→ 按序填表 N 步（每步 web-first 断言）→ `setOffline(true)`（同时确认 `navigator.onLine` UI 角标出现=overrideNetworkState 生效）→ 继续操作并断言全部走缓存/本地队列 → 恢复在线 → 断言队列回放完成+终态数据一致。
2. **profile 分层挂载**：全局 Slow 3G 只挂在独立的 `network` project，不污染主流程用例的时钟预算；主流程用例仅用"单接口限速规则"（urlPattern 精确到关键 API），让 flaky 归因可定位到具体规则（ruleId 入 trace）。
3. **边缘 fallback 场景**：对 edge 域名加 intercept（BiDi）或 CDP 规则，先 failRequest 主 edge，断言 app 按序降级到备用域/CDN，再 provideResponse 恢复，断言无重复提交（幂等）。
4. **每步断言双锚点**：网络条件切换后，除 UI 断言外必断 `navigator.onLine`/连接状态 UI 指示，避免"限速没生效却通过"的假绿。

## 4. token 效率要点

- CDP/BiDi 命令名固定成 fixture 封装（`withNetworkProfile('slow-3g')`），用例正文一行调用，AI 生成/阅读成本最低。
- 文档取用：CDP 只查 Network 域方法表 + BiDi 只查 emulation/network 两节；Playwright SW 页一篇即覆盖激活等待与路由归因。
- profile 常量表集中一处（见下），用例引用名字而非数字。

## 5. 可复用清单

- 工具：Playwright CDPSession（Chromium）、WebDriver BiDi `network`/`emulation` 模块（跨浏览器）、`context.route()`。
- 模式：就绪信号（controllerchange）、规则首命中限速、navigator 状态与真实限速分离、failRequest→降级断言→provideResponse 恢复三段式。
- profile 骨架（bytes/sec）：

```ts
const PROFILES = {
  'slow-3g':  { latency: 400, downloadThroughput: 50 * 1024,  uploadThroughput: 50 * 1024 },
  'fast-3g':  { latency: 150, downloadThroughput: 200 * 1024, uploadThroughput: 94 * 1024 },
  'offline':  { offline: true },
};

async function withNetworkProfile(page, name, urlPattern = '') {
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Network.enable');
  await cdp.send('Network.emulateNetworkConditionsByRule', {
    matchedNetworkConditions: [{ urlPattern, ...PROFILES[name] }],
  });
  if (name === 'offline')
    await cdp.send('Network.overrideNetworkState', { offline: true, latency: 0,
      downloadThroughput: -1, uploadThroughput: -1 });
  return cdp; // 用例尾负责 reset：emulateNetworkConditionsByRule 传空规则
}
```

- SW 激活等待骨架：`page.evaluate` 内 `getRegistration()` + `controllerchange` Promise。

## 6. 参考来源

- CDP Network 域：https://chromedevtools.github.io/devtools-protocol/tot/Network/
- W3C WebDriver BiDi（emulation/network 模块）：https://w3c.github.io/webdriver-bidi/
- Playwright Service Workers：https://playwright.dev/docs/service-workers
