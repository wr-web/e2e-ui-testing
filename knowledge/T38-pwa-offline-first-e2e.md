# T38 PWA / offline-first e2e 全生命周期

## 1. 一句话结论

PWA e2e 的可落地组合：**Playwright 管 SW 生命周期与网络层（Chromium-only）+ `page.evaluate` 管 Cache/IndexedDB 存储断言 + 测试钩子/合成事件注入 sync 与 install 事件**；一切按序流程以 `serviceworker` 事件 + `controllerchange` 激活等待为第 0 步就绪信号。

## 2. 核心方法

### A. 生命周期编排（Playwright）
- 捕获 SW 实例：`const swPromise = context.waitForEvent('serviceworker'); await page.goto(...); const sw = await swPromise`（事件在 SW 控制页面**之前**触发）。
- 激活等待原语（实现无关）：`getRegistration()` 查 `active?.state === 'activated'`，否则挂 `controllerchange` Promise——所有依赖 SW 的步骤必须先过此门。
- 首次加载陷阱：默认 consistency，首屏页面不受 SW 控制；需 reload 或 SW 内 `clients.claim()` 才接管，测试须显式二选一。
- 更新流可观测链：`reg.update()` → `updatefound` → `statechange`（installing→installed→activating→activated）；`skipWaiting()` 跳过 waiting（等待零客户端），决定"单版本运行"语义。
- 对照实验：`use: { serviceWorkers: 'block' }` 验证 SW 是纯优化（功能等价）而非隐藏功能依赖。
- 已知限制：SW 主脚本的更新请求不可路由（issue #14711）；仅 Chromium 支持。

### B. 网络 / fetch 链断言
- 事件 owner 区分：`browserContext.on('request')` 中 `request.serviceWorker()` 非空 = SW 发起，此时 `request.frame()` **抛异常**，通用记录器必须先判空。
- `response.fromServiceWorker()` 断言页面请求被 SW `respondWith` 接管（offline-first 生效证据）。
- 路由可见性：只有 SW 实际出网的请求可被 `context.route` 拦截；被 SW 缓存命中的 page 请求根本不触网。
- 离线编排：`context.setOffline(true)` 是 context/网络层，覆盖 SW 请求；**区别于 DevTools offline 复选框（仅页面级，SW 照常出网）**——Workbox 官方明确警告。

### C. Cache Storage 断言（page.evaluate 三件套）
- `caches.keys()` 快照比对：升级流后断言仅余 `expectedCaches`（旧版本缓存被 activate 清理）。
- `caches.open(name)` → `cache.keys()`：预缓存清单覆盖断言（manifest 资产逐一在册）。
- `cache.match(url)`：断言响应 status/headers；缓存名加站点前缀（`myapp-static-v1`）防同域多站串删。

### D. Background / Periodic Sync 触发注入
- 入队证据：IndexedDB `workbox-background-sync` 库 `requests` store 可断言排队条目（tag = `workbox-background-sync:<queueName>`）。
- sync 触发三法按真实度梯度：恢复网络等浏览器自触发（不可控、flaky）＞ CDP `BackgroundService` 域观测 sync 注册事件 ＞ SW 内测试钩子 `postMessage('TEST_REPLAY') → queue.replayRequests()`（确定性，注入首选）。
- `fetchDidFail` 只对网络异常入队；要重试 5xx 需自定义 `fetchDidSucceed` 抛错插件——测试矩阵应含此两类。
- Periodic Sync：只断言 `registration.periodicSync.register()` 成功 + `permissions.query({name:'periodic-background-sync'})` 状态，绝不等待真实周期；`forceSyncFallback` 覆盖无 API 浏览器。

### E. Manifest 与安装性 / beforeinstallprompt
- 静态断言：`link[rel="manifest"]` 取 href → fetch 解析 → 校验 name/icons(192+512)/start_url/display。
- 双轨自动化：
  - 真实轨：`page.addInitScript` 拦截 `beforeinstallprompt` 存 `window.__bip` 并 `preventDefault()`——事件触发即证明可安装性达标，随后驱动应用自定义安装按钮 → `__bip.prompt()` → 断言 `userChoice`。
  - 合成轨：addInitScript 派发合成事件，确定性测试"延迟提示→按钮显现→点击流"应用逻辑（不等浏览器启发式）。

## 3. 对"按序操作 UI 控件核心流程"的落地启示

- **第 0 步就绪信号**：任何依赖 SW 的多控件序列，第一步固定为"等 SW activated"，否则后续步骤产生顺序敏感 flaky。
- **离线/在线是虚拟控件**：`setOffline` 作为步骤插入操作序列（如：填表单→离线→提交→断言入队→在线→断言同步→断言 UI 收敛），每步后用 `fromServiceWorker`/IndexedDB 断言中间态。
- **版本升级天然多步剧本**：install(v1)→断言 cache v1→部署 v2→`updatefound`→断言 waiting→触发 skipWaiting→断言 `controllerchange`→断言旧缓存清理→断言新 UI 生效，每步一个事件锚点。
- **每步断言双轨**：网络层（事件/路由日志）+ 存储层（Cache/IDB 快照）交替断言，失败可定位到"未接管/未入队/未清理"具体环节。

## 4. token 效率要点

- 生命周期与同步断言全走事件监听 + evaluate 返回值，零截图；截图只留 UI 里程碑（安装按钮、离线提示条）。
- SW 内状态用一次性 evaluate 聚合返回（keys+match 结果打包），避免多次往返。
- 研究侧 3 页分工明确：Playwright=API 支持面、web.dev=生命周期语义、Workbox=测试配方；404 页立即换官方模块页不纠缠。

## 5. 可复用清单

- `waitForSWActivation(page)`：getRegistration + controllerchange 原语（Playwright 官方实现无关版）。
- 路由分流骨架：`context.route('**', r => r.request().serviceWorker() ? r.fulfill(...) : r.continue())`。
- 缓存断言三件套 evaluate 片段（keys 快照 / open→keys 覆盖 / match 响应头）。
- SW 测试钩子：`self.addEventListener('message', e => e.data==='TEST_REPLAY' && queue.replayRequests())`。
- beforeinstallprompt 拦截器 addInitScript（真实轨 + 合成派发两版）。
- 工具：Playwright（SW API、`newCDPSession` BackgroundService 域、setOffline）、Workbox（Queue/replayRequests/BackgroundSyncPlugin）、Lighthouse CI（installable 审计可选）。

## 6. 参考来源

- https://playwright.dev/docs/service-workers
- https://web.dev/articles/service-worker-lifecycle
- https://developer.chrome.com/docs/workbox/modules/workbox-background-sync
- https://github.com/microsoft/playwright/issues/14711 （SW 主脚本更新不可路由）
