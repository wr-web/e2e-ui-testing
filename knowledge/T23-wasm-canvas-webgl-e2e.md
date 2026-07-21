# T23 · WASM/Canvas/WebGL 非传统 DOM 界面的 e2e 策略

## 1. 一句话结论

画布类界面没有可定位 DOM，e2e 的第一原则是「断言语义状态（scene/store/查询 API），像素 diff 只做最后一道守门」；操作走坐标事件流 + 就绪信号，渲染层靠确定性环境（种子/时钟/GPU）兜底。

## 2. 核心方法（要点式）

- 分层（自底向上）：
  1. 逻辑层：jsdom/单元 + 事件分发（Excalidraw 全量 .test.tsx：dragCreate/move/rotate/lasso/shortcuts，全部断言 appState/scene JSON，零截图）；
  2. 渲染层：fixture 文件夹化 render tests（MapLibre：style.json + expected.png，像素 diff 阈值比对）；
  3. e2e 层：少量 smoke，真实浏览器走「坐标事件 + 语义断言」。
- 操作方式（无 locator 可用时）：
  - `page.mouse.move/down/up/wheel` + `page.keyboard`，坐标一律取 `canvas.boundingBox()` 相对偏移，禁写绝对坐标；
  - 优先键盘快捷键驱动（画布应用几乎都有全量 shortcut），比拖拽稳定一个量级；
  - jsdom 级用 `dispatchEvent(pointerdown/pointermove/pointerup)` 直达组件，绕过浏览器输入管线。
- 语义断言三通道（替代像素）：
  1. 应用状态：`page.evaluate(() => window.__app.getScene())` 读 store/scene JSON 做对象级断言；
  2. 查询 API：如 `map.queryRenderedFeatures(point/bbox, {layers})`——「点一下问这里渲染了什么」，天然语义化；
  3. 导出接口：WASM 模块经 `page.evaluate` 调导出函数/读内存（cwrap/HEAP），白盒验证。
- 就绪信号替代 sleep：
  - 地图：`map.on('idle')`（所有 source 加载+渲染完成）；
  - 通用：app 侧暴露 `window.__renderReady` Promise / 帧计数器，测试 await 信号而非 timeout。
- 像素断言（仅渲染层必须时）的确定性前提：
  - 固定随机种子、冻结时钟/动画帧（Playwright `page.clock`）；
  - 固定 devicePixelRatio、视口、字体（容器内装字体）；
  - CI 用 SwiftShader/ANGLE 软渲染，GPU 跨机器像素不可比；
  - WebGL 截图前需 `preserveDrawingBuffer:true` 或帧内同步 `toDataURL`，否则读到空缓冲。
- 测试纪律（MapLibre 原则，泛化适用）：
  - 不共享用例间变量，fixture 全包进 `create()` 工厂；
  - 不 mock 内部领域对象（mock 困难=接口该重构）；
  - 一用例一断言（返回值或全局副作用）；
  - 禁真实网络，nise/MSW fake server；
  - 输入空间划分找边界用例。

## 3. 对「按序操作核心流程」的落地启示

- 编排不变：仍是「原子动作→任务→场景」三层，只是原子动作实现从 locator.click 换成 `canvas.mouseAt(x,y).dragTo(x2,y2)` / `shortcut('Ctrl+D')`；每步后断言换成「scene JSON 匹配 / queryRenderedFeatures 命中 / 状态字段值」。
- 失败定位：步骤断言带语义描述（"拖建矩形后应有 1 个 rectangle 且 w=100"），比像素 diff 的 "3.2% mismatch" 可读得多；像素 diff 只放场景末尾做守门。
- 录制：codegen 对画布只能录到坐标点击，需人工/AI 把坐标步骤翻译成语义步骤（拖建→断言元素），坐标一律参数化为相对偏移。
- 多控件按序：画布内「控件」= 工具/图层/对象，用键盘 shortcut + 状态断言组合即可完整覆盖「选工具→绘制→选中→改属性→删除」全链路。

## 4. token 效率要点

- 语义断言返回 JSON（小）远优于截图给 VLM 判读（大且贵）；只在守门步骤产截图。
- fixture 文件夹化（一个目录=一个用例：输入 style/scene + 期望），新增用例零代码，AI 生成成本低。
- 查询 API 返回值可先 filter 再断言，只把关键字段放进 prompt/断言，避免整树 diff。
- render tests 与 e2e 分离：渲染回归不进 e2e 套件，CI 反馈快、日志小。

## 5. 可复用清单

- 工具：Playwright（mouse/keyboard/page.clock/evaluate）、pixelmatch（渲染 diff）、nise/MSW（禁真实网络）、SwiftShader（CI 软渲染）。
- 模式：canvas 相对坐标 helper；`window.__testHook` 暴露 scene/store；idle/ready 就绪信号；fixture 文件夹 render test；shortcut 优先于拖拽。
- 代码骨架（Playwright）：
  ```ts
  const box = (await page.locator('canvas').boundingBox())!;
  const at = (x: number, y: number) => [box.x + x, box.y + y] as const;
  await page.mouse.move(...at(50, 50));
  await page.mouse.down(); await page.mouse.move(...at(150, 120)); await page.mouse.up();
  await page.evaluate(() => window.__app.ready);           // 就绪信号
  const scene = await page.evaluate(() => window.__app.getScene());
  expect(scene.elements).toHaveLength(1);                  // 语义断言
  ```

## 6. 参考来源

- https://raw.githubusercontent.com/maplibre/maplibre-gl-js/main/test/README.md （render tests / 测试纪律）
- https://github.com/excalidraw/excalidraw/tree/master/packages/excalidraw/tests （画布应用语义断言测试结构）
- 检索入口 https://html.duckduckgo.com/html/ 本次被反爬拦截，改用已知仓库直采
