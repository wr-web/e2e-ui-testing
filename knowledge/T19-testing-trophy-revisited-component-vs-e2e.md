# T19 测试分层 ROI 重定义：组件交互测试 vs 全链路 e2e

## 1. 一句话结论

2024-2026 格局下，Testing Trophy 依然成立但"集成层"已被重新定义：Storybook play function（Vitest addon，真浏览器）与 Playwright CT（experimental）把大量原属 e2e 的多控件交互断言下沉到组件层，全链路 e2e 应收敛为只覆盖跨页面/跨系统编排的少量关键路径，按"信心/成本比"分配投入。

## 2. 核心方法（要点式）

### Testing Trophy 的 ROI 逻辑（Kent C. Dodds，2018-）
- 分层：Static（TS/ESLint）→ Unit → Integration（重心）→ E2E（顶端少量）。
- 越往上：写/跑/维护越贵，但单条用例信心越高 → 按 ROI 分配，而非按覆盖率。
- 覆盖率超 ~70% 后收益递减；不追 100%，不测无逻辑代码。
- 不测试实现细节（refactor 时不应改测试）；少 mock——mock 即放弃对被测方与被 mock 方集成的信心。
- "A 渲染 B"这类孤立 unit 测试价值低；验证协作正确的集成测试常可替代多个孤立单测。

### Storybook interaction tests（v10.5，集成层主力）
- 形态：story 提供初始态，`play` 函数内 `canvas`（Testing Library 查询）+ `userEvent`（click/type/selectOptions/hover/tab）+ `expect`（Vitest + jest-dom 匹配器）+ `fn()` spy 断言回调。
- 全部 `await`，从而在 Interactions 面板逐步回放/暂停/回退调试；`step('标签', fn)` 给复杂流程分组、形成可折叠步骤树。
- 生命周期：`play({mount})` 先造数据再渲染；meta/preview 级 `beforeEach`（可返回 cleanup）、`beforeAll`、`afterEach`（只断言不复位）。
- 模块 mock：`__mocks__` 自动替换 + 导入后可直接断言 `toHaveBeenCalled()`。
- 执行：Vitest addon 统一 UI/编辑器/CLI/CI；真浏览器渲染，告别 JSDOM 假 DOM 限制。
- 调试杀手锏：permalink——发布 Storybook 后任何人在 PR 里用 URL 复现失败现场，零环境配置。
- 官方边界提示：interaction tests 全量铺到每个组件维护昂贵，应与 visual testing（Chromatic 截图）组合，用更低维护成本拿全量外观覆盖。

### Playwright Component Testing（experimental，同套 API 下沉）
- `mount()` fixture：测试在 Node 跑、组件在真浏览器跑——真实点击/布局/视觉回归 + Node 全能力（trace、并行、参数化）。
- Node↔browser 边界限制：props 只能是可序列化对象；回调返回值只能 await 不能同步 → 对策：为每个被测场景写"测试专用包装组件"（story 文件导出），把复杂对象在浏览器侧转成简单值再回传。
- mock 不跨界：`vi.mock()` 只影响 Node 进程；组件侧用 `beforeMount`/`hooksConfig` 注入路由/Pinia/router state，网络层用实验性 `router` fixture（直接复用 MSW handlers）。
- 全局态复位：CT 复用 context/page 提速，依赖 localStorage/单例的组件必须在 beforeMount 复位。
- 反模式警示：不访问组件实例/内部方法，只从用户视角点击与断言可见性——用户视角失败=真 bug。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- 分层决策：多控件按序交互（输入→选择→提交→断言结果态）若发生在单页面/单特性内 → 下沉到 Storybook play 或 Playwright CT；只有跨页面跳转、真实后端串联、认证态流转才留给 e2e。
- 同一套心智模型贯穿三层：`userEvent.type → click → expect(...).toBeVisible()` 在 story 层与 Playwright e2e 层几乎同构，用例可上下迁移，团队只需一套"按序操作+步断言"写法。
- `step()` 分组即任务流编排：把"填表"/"提交"/"校验结果"包成带标签的 step，与 T02 的原子→任务→场景三层结构在组件层同构落地，失败定位到 step 粒度。
- 定位器纪律一致：canvas 查询优先级（role > label > text > testId）与 Playwright 定位器最佳实践同源，组件层养成的 role-based 定位习惯直接提升 e2e 鲁棒性。
- 调试效率：e2e 失败用 trace viewer；组件层失败用 Interactions 面板逐步回放 + permalink 分享——按层选工具，别把组件级 bug 拿到 e2e 里去复现。
- 维护配比建议：核心流程的交互变体（校验失败、边界输入、加载态）放组件层穷举；e2e 只保留 happy path + 关键异常路径各一条。

## 4. token 效率要点

- 组件层用例更短（无导航、无全页快照），AI 生成/修改时代码上下文小一个量级。
- permalink/Interactions 面板的步骤树本身就是结构化失败信息，喂给 AI 修 bug 时无需贴整段 DOM。
- Playwright CT 复用 context/page 提速，CI 反馈快 → 减少"等 CI"的轮询消耗。
- visual testing（截图基线）以近零文本 token 覆盖外观回归，替代大量 CSS/布局断言代码。

## 5. 可复用清单

- 模式：story + play（canvas/userEvent/expect/fn/step）= 组件级任务流；包装组件（story 文件导出）解决 CT 序列化限制。
- 生命周期模板：preview 级 `beforeEach` 复位全局态（MockDate 等）返回 cleanup；meta 级 `beforeEach` 处理组件特有状态。
- 网络：Playwright CT `router.use(...mswHandlers)` 直接复用 T17 的 MSW 契约层。
- 分层配比：静态检查 → 组件交互（大量）→ 全链路 e2e（少量关键路径）→ 视觉回归（Chromatic）并行兜底。
- 工具：Storybook 10 Vitest addon、Playwright experimental-ct、Chromatic。

## 6. 参考来源

- https://kentcdodds.com/blog/write-tests （Testing Trophy 原文）
- https://storybook.js.org/docs/writing-tests/interaction-testing （Storybook 10.5 interaction tests）
- https://playwright.dev/docs/test-components （Playwright CT experimental）
