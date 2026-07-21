# T26 · WebDriver BiDi 协议 e2e 新范式

## 1. 一句话结论

WebDriver BiDi 是 W3C 标准化的双向（WebSocket）浏览器自动化协议，融合 Classic 的跨浏览器性与 CDP 的低级控制/实时事件，用「命令 + 事件订阅」模型把"操作-等待-断言"从轮询拉取改为推送驱动，是多控件按序流程测试的下一代底座。

## 2. 核心方法（要点式）

- **传输与消息**：WebSocket 长连接；CDDL 定义三类消息——Command（id+method+params）、CommandResponse/ErrorResponse、Event（type:"event"）。命令异步、可并发、可乱序完成，靠 id 配对。
- **模块化设计**（10 个 module，命令/事件均以 `module.name` 命名）：
  - `session`：`subscribe`/`unsubscribe`，订阅可全局 / 按 top-level context / 按 userContext 三种粒度。
  - `browsingContext`：create/navigate/activate/getTree/locateNodes（内建 Locator）/captureScreenshot/handleUserPrompt/setViewport/startScreencast；事件 contextCreated、navigationStarted/Committed/Failed、domContentLoaded、load、userPromptOpened/Closed、download* 等 14 种。
  - `network`：`addIntercept` + `continueRequest/failRequest/provideResponse/continueWithAuth` 实现 CDP-free 拦截改写；`addDataCollector/getData` 收集响应体；`setExtraHeaders/setCacheBehavior`；事件 beforeRequestSent→responseStarted→responseCompleted/fetchError/authRequired 全生命周期。
  - `script`：`evaluate/callFunction`（handle 引用 JS 对象）、`addPreloadScript`（页面加载前注入，等同 initScript）、realm 沙箱、Channel 双向通信；事件 realmCreated/Destroyed、message。
  - `log`：`log.entryAdded` 实时推 console/JS 异常。
  - `input`：performActions/releaseActions/setFiles（Trusted 输入）；事件 fileDialogOpened。
  - `emulation`：geolocation/locale/timezone/UA/networkConditions/forcedColors/touch 等 override。
  - `storage`：跨分区 cookie 读写删。
  - `browser`：userContext（≈Playwright BrowserContext 的协议级化身）创建/销毁、窗口状态、下载行为。
  - `webExtension`：install/uninstall。
- **设计权衡**（Chrome 博客）：不做 CDP 克隆（跨浏览器可实现性）；为远程高延迟场景最小化 roundtrip（如对象 ID+值一次返回，CDP 需两次）；WPT 测试套件作为各浏览器实现的 source-of-truth（wpt.fyi 可查实现进度）。
- **定位**：BiDi 不取代 CDP（CDP 继续服务调试），但让 Puppeteer/Selenium/WebdriverIO 获得统一跨浏览器低级能力；扩展模块以 `前缀:模块` 命名。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

1. **断言从轮询变订阅**：按序流程中"点击→等待加载→断言"可改为订阅 `browsingContext.load` / `network.responseCompleted` / `log.entryAdded`，事件到达即触发下一步，消除 sleep 与显式等待超时猜值，降 flaky。
2. **步骤级失败定位增强**：每步操作同时挂 `network.fetchError` + `log.entryAdded`（JS exception）监听，步骤失败时直接拿到网络/控制台证据，无需事后翻 trace。
3. **拦截不依赖 CDP**：`network.addIntercept`+`provideResponse` 在 Firefox/Chrome 同构，mock 接口数据、注入故障（failRequest 模拟 5xx/超时）可写一次跑多浏览器——混沌/降级用例标准化。
4. **userContext 隔离**：协议级多身份/多租户并行（如协作编辑 A/B 双视角、不同角色权限流程），替代开多浏览器实例，省资源。
5. **preload script 稳态前置**：`script.addPreloadScript` 在任何页面脚本前注入（打桩时钟、seed 随机数、注入 testid 钩子），比 addInitScript 更标准化。
6. **用户提示自动化**：订阅 `userPromptOpened` + `handleUserPrompt` 处理 alert/confirm，不再因意外弹窗挂死顺序流。
7. **采用路径**：现阶段不必手写协议——Selenium `webSocketUrl=true`/`enable_bidi`、Puppeteer `browser==='firefox'`+BiDi、WebdriverIO v9 均已封装高层 API；Playwright 以自有协议为主，BiDi 作补充（如 Firefox 支持）。新框架选型把 BiDi 支持度列为评估项。

## 4. token 效率要点

- 事件订阅替代轮询截图/DOM 快照：只在事件触发时把最小上下文喂给 LLM/agent，顺序流程中间步骤零 token。
- 订阅按 context/userContext 收窄粒度，避免全局事件洪水冲垮上下文窗口。
- `network.addDataCollector` 限流收集响应体（设 maxDataSize），按需 `getData` 取用，而非全量 dump HAR。
- `browsingContext.getTree` 一次拿上下文树，比逐级查询 frame 省 roundtrip，也省 agent 推理步数。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

**工具**：
- Selenium 4.x：`options.enable_bidi=True`（Py）/`setCapability("webSocketUrl", true)`（Java），高层 network/script/logging 命名空间。
- Puppeteer 23+：`puppeteer.launch({ browser: 'firefox', protocol: 'webDriverBiDi' })`。
- WebdriverIO v9+ 原生 BiDi；wpt.fyi/results/webdriver/tests/bidi 查浏览器实现覆盖。

**事件驱动步骤骨架（伪码）**：
```python
bidi = driver.bidi_connection          # webSocketUrl=true 已开启
await bidi.session.subscribe(events=[
    "browsingContext.load", "network.responseCompleted",
    "log.entryAdded"], contexts=[ctx])
errors = []
bidi.on("log.entryAdded", lambda e: errors.append(e) if e.level=="error" else None)

async def step(action, until_event):
    fut = bidi.wait_for(until_event, timeout=10)   # 事件即就绪信号
    await action()                                  # click / fill / select
    await fut                                       # 不 sleep
    assert not errors, errors                       # 每步内联断言

await step(lambda: click("#login"),  "network.responseCompleted")
await step(lambda: click("#submit"), "browsingContext.load")
```

**网络拦截骨架（BiDi 版）**：
```python
await bidi.send("network.addIntercept", {
  "phases": ["beforeRequestSent"],
  "urlPatterns": [{"type": "pattern", "pathname": "/api/orders"}]})
bidi.on("network.beforeRequestSent",
  lambda e: bidi.send("network.failRequest", {"request": e.request.id}))
```

## 6. 参考来源

- W3C 规范（Editor's Draft 2026-07）：https://w3c.github.io/webdriver-bidi/
- Chrome for Developers 博客《WebDriver BiDi — the future of cross-browser automation》：https://developer.chrome.com/blog/webdriver-bidi
- Selenium BiDi 文档（启用方式 + 高层 API 导航）：https://www.selenium.dev/documentation/webdriver/bidi/
- 实现进度（WPT dashboard）：https://wpt.fyi/results/webdriver/tests/bidi
