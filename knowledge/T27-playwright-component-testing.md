# T27 Playwright 组件测试（CT）机制 × CT vs 全链路 e2e 分工决策矩阵

## 1. 一句话结论

Playwright CT（experimental）= "测试在 Node、组件在真浏览器"：Vite 打包组件到本地静态服务器，`mount()` 导航 facade 页渲染并回传事件；组件级多控件按序交互（含变体穷举）应下沉 CT，跨页面/真后端/认证流转留给 e2e——按决策矩阵切边界，同一套 locator+web-first 断言写法贯通两层。

## 2. 核心方法（要点式）

### 运行机制（under the hood）
- 测试启动 → Playwright 汇总全部 `mount` 涉及的组件清单 → Vite 打成 bundle → 本地静态服务器托管。
- `mount()` 时浏览器导航到 facade 页 `/playwright/index.html`（必须含 `#root` + 引 `playwright/index.{ts,tsx}` 注入主题/全局样式），渲染组件；事件 marshal 回 Node 供断言。
- 适配器：`@playwright/experimental-ct-{react,vue,svelte,solid}`，均为 `@playwright/test` 的薄封装，仅加 `mount` fixture + CT 配置项；trace/并行/参数化/UI Mode 全套继承。
- 安装：`npm init playwright@latest -- --ct` 生成 `playwright/index.html` + `index.ts` + 示例 spec。

### Node↔browser 序列化边界（CT 第一约束）
- props 只能是可序列化 plain 对象（string/number/date/plain object）；Node 对象（如 `process`）传不过去。
- 回调返回值无法同步回传（组件侧只能 await）→ **对策：`.story.tsx` 包装组件**——浏览器侧把复杂对象转简单值（如 `media → media.name`）再回调；每个被测场景导出一个 story，天然形成可测场景清单。
- 模块 mock 不跨界：`vi.mock()` 只在 Node 进程生效 → 组件侧依赖改走 `hooksConfig` + `beforeMount` 注入。

### 环境注入：hooks + hooksConfig
- `playwright/index.tsx` 中 `beforeMount<HooksConfig>(async ({ App, hooksConfig }) => ...)`：按测试传入的配置包路由（`BrowserRouter`）、挂 Pinia（`createTestingPinia({ initialState: hooksConfig?.store })`）、装假服务器；`afterMount` 做清理。
- 测试内 `mount<HooksConfig>(<Page/>, { hooksConfig: { enableRouting: true } })` 逐测试传参——**用数据声明环境，而非全局 if/else**。
- 网络：实验性 `router` fixture——`router.route(url, handler)` 同 `page.route()`；或 `router.use(...mswHandlers)` **直接复用 MSW handlers**（与 T17 契约层打通），`beforeEach` 装公共 handler + 测试内装一次性 handler。

### 组件生命周期 API
- `mount()` 返回指向组件根部的 locator，之后一切同普通 Playwright：`click/fill/expect(...).toBeVisible()`。
- `component.unmount()`：测卸载行为——"确认离开"弹窗、事件解绑/内存泄漏清理。
- `component.update(<C msg="new"/>)`：变更 props/slots/events，测 props 驱动的状态迁移（React JSX 直传；Vue 传 `{props, on, slots}`）。

### 性能与隔离
- CT 跨测试**复用 context/page** 提速（重置后功能等价于每测新 context）→ 依赖 localStorage/cookie/单例/router state 的组件必须在 `beforeMount` 或测试 setup 复位到已知基线。
- 纪律：每个测试内各自 `mount`（禁 `beforeEach` mount，防状态归属不清与测试耦合）；**不访问组件实例/内部方法**，只从用户视角交互与断言——用户视角失败=真 bug。

### Vite 集成
- 不复用项目 `vite.config`；在 Playwright 配置 `use.ctViteConfig` 中拷贝 alias 与插件——一旦自定义 plugins 须自行带上框架插件（如 `vue()`）。
- CSS/预处理器由 Vite 自动处理；CSS Modules 硬性要求 `*.module.{css,scss,...}` 命名。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

### CT vs e2e 决策矩阵

| 维度 | Playwright CT | 全链路 e2e |
|------|---------------|-----------|
| 被测单元 | 单组件/组件树（story 边界内） | 跨页面、跨系统旅程 |
| 后端/网络 | 必 mock（router/MSW） | 真实或准真实后端 |
| 认证/会话 | 不支持真登录流转 | 真认证、storageState 复用 |
| 速度/flaky | 快（无导航、context 复用）、低 flaky | 慢、受环境影响大 |
| 适合覆盖 | 单页表单内多控件按序交互的**变体穷举**（校验失败/边界输入/加载态/卸载确认） | happy path + 关键异常路径各一 |
| 不适合 | 跨域跳转、真三方集成、下载到磁盘等全栈行为 | 每组件每状态的穷举（维护爆炸） |

### 核心流程落地
- 单特性内"输入→选择→提交→断言结果态"的按序流程放 CT：mount 后写法与 e2e 完全同构（locator + web-first 断言），用例可在两层间上下迁移（呼应 T19）。
- props 驱动的 UI 状态机用 `update()` 逐步推进并逐段断言；离开确认/清理逻辑用 `unmount()` 断言——这两类在 e2e 里极难构造。
- story 文件即"组件任务流清单"：每个 story 一个交互场景，与 T02 原子→任务→场景三层结构在组件层对齐。
- 失败定位：CT 用 trace viewer 逐步回放；组件级 bug 不要到 e2e 层复现。

## 4. token 效率要点

- CT 用例无导航、无全页 DOM，代码与失败上下文比 e2e 小一个量级，AI 生成/修复成本低。
- story 包装组件把复杂对象收敛为简单回调值 → 断言只需比对字符串/数字，无需贴大对象。
- `router.use(...mswHandlers)` 复用既有 MSW 契约，零新增 mock 代码。
- context/page 复用使 CI 反馈快，减少"等 CI-贴日志"轮询消耗。

## 5. 可复用清单

- 初始化：`npm init playwright@latest -- --ct` → `playwright/index.html`(#root) + `index.ts`(主题/全局)。
- 骨架：`test('...', async ({ mount, router }) => { await router.use(...handlers); const c = await mount<HooksConfig>(<Page/>, { hooksConfig }); await c.getByRole(...).click(); await expect(c).toContainText(...); await c.update(...); await c.unmount(); })`。
- 模式：`.story.tsx` 包装组件解序列化限制；`beforeMount + hooksConfig` 注入路由/Pinia；`beforeMount` 复位 localStorage/单例。
- 配置：`use.ctViteConfig`（alias + 框架插件）；CSS Modules 改名 `*.module.*`。
- 工具：`@playwright/experimental-ct-{react,vue,svelte,solid}`、MSW、@pinia/testing。

## 6. 参考来源

- https://playwright.dev/docs/test-components （CT 官方文档：机制/story/hooks/router fixture/FAQ）
- knowledge/T19-testing-trophy-revisited-component-vs-e2e.md （分层 ROI 与 Storybook play 对比，T27 的上层衔接）
