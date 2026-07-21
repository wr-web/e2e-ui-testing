# T24 · 微前端 Module Federation 下的跨团队 e2e 编排

## 1. 一句话结论

微前端 e2e 的核心矛盾是"独立部署"与"整体验证"：正解是**每个子应用自测 + 基于 manifest/契约的集成验证 + 极少量跨应用关键旅程 e2e**，e2e 只测组装与契约，不测各应用内部逻辑。

## 2. 核心方法（要点式）

### 架构基线（Cam Jackson / martinfowler.com）
- 微前端 = "可独立交付的前端应用组合成整体"；container（壳）负责公共元素、鉴权、导航、决定何时何地挂载子应用。
- 运行时集成为主流（构建时集成会造成 lockstep 发布，应避免）：JS 全局函数入口（`window.renderX(containerId, history)`）或 Web Components 自定义元素。**render/unmount 函数签名 = 容器与子应用之间的关键契约**，必须轻量、显式、审慎演进。
- 跨应用通信三选一：Custom Events（间接、低耦合但契约模糊）、容器向下传 callback/data（契约显式）、地址栏路由（URL 即消息）。避免共享状态/共享 store。

### 测试分层（Fowler 测试节）
- 每个微前端拥有自己完整的自动化测试套件（单测覆盖业务/渲染逻辑），与单体前端无异。
- **集成缝隙**只在两处：① 容器×子应用的组装（页面在 URL 下正确加载对应子应用，断言该子应用硬编码标题即可）；② 跨越多个子应用的用户旅程——只验证"集成成立"，不重复验证内部逻辑。
- 用 consumer-driven contracts（CDC）直接声明子应用间的交互契约，替代脆弱的集成环境功能测试。

### Module Federation 2.0 带来的可验证契约物
- `mf-manifest.json`（producer 构建产物）：声明 exposes、remoteEntry、可预载 JS/CSS、shared 依赖名+版本、类型文件 URL——是 producer→consumer 的**运行时说明书**，可直接充当契约测试输入。
- Snapshot：Manifest 的预解析版，可由部署服务提前生成下发，减少一次请求；也支撑本地代理调试（用本地 producer 替换生产页中的某个远程）。
- 运行时诊断链：Manifest 可达？字段完整？Snapshot 能解析 remoteEntry？remoteEntry 加载成功？expose 存在？——**失败定位可精确到加载阶段**。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **流程切分原则**：跨子应用的核心流程（如下单跨 browse→order→profile）在 e2e 层只保留一条"黄金旅程"，按序操作中断言点放在**应用边界**（路由切换后目标子应用容器挂载完成、契约数据传递正确），而非每个控件。
- **挂载即断言**：子应用异步加载，e2e 第一步必须等挂载完成信号（容器元素出现 + 子应用 render 完成标记），再开始控件操作序列——否则 flaky 重灾区。
- **环境组装策略**（三档，成本递增）：
  1. 本地 dev：被测子应用本地跑，其余远程指向 staging（Manifest 代理替换）；
  2. PR 预览：部署服务生成 Snapshot，把 PR 版本 producer 注入整体页跑 e2e（独立部署的集成验证）；
  3. 生产冒烟：全真实远程，只跑黄金旅程。
- **共享 fixture 治理**：测试数据/认证 token 由容器统一注入（登录一次，token 下发各子应用）；fixture 属"跨团队共享资产"，需设 custodian 团队，禁止塞业务逻辑。
- **版本兼容矩阵**：shared 依赖（React 等）版本错配是微前端特有故障，e2e 前加一道 Manifest 静态校验（shared 版本符合预期组合）可在 CI 早期拦截。

## 4. token 效率要点

- e2e 数量硬性克制：组装测试只断言"该子应用在场"（一个标题/根节点），旅程测试只覆盖边界契约，内部逻辑全部下沉单测——直接减少 AI 生成/维护用例的 token 总量。
- 契约先行：CDC + `mf-manifest.json` 静态校验都是机器可读的轻量检查，能在不启动浏览器的情况下排除大部分集成断裂，把昂贵的 e2e 留给真正需要浏览器的场景。
- 失败定位模板化：按"Manifest→Snapshot→remoteEntry→expose"四段式输出失败阶段，避免让 AI 通读整份 trace。

## 5. 可复用清单

- 模式：容器 render/unmount 契约签名；URL 即跨应用消息；BFF per micro-frontend；CDC 替代集成环境功能测试。
- 工具：Module Federation 2.0（mf-manifest/snapshot、Chrome DevTools、本地代理）、Pact（CDC）、Playwright（跨应用旅程）、部署服务（Snapshot 预生成 + PR 预览注入）。
- 代码骨架（挂载等待）：
  ```ts
  // e2e：等待微前端挂载完成再操作
  await page.goto('/order');
  await page.waitForSelector('#order-container [data-mfe-ready="order"]');
  await expect(page.getByRole('heading', { name: 'Restaurant order' })).toBeVisible();
  // 此后才进入按序控件操作序列
  ```
- 代码骨架（Manifest 契约校验）：
  ```ts
  const mf = await (await fetch(`${host}/mf-manifest.json`)).json();
  expect(mf.exposes.map(e => e.name)).toContain('./App');
  expect(mf.shared.find(s => s.name === 'react').version).toMatch(/^18\./);
  ```

## 6. 参考来源

- https://martinfowler.com/articles/micro-frontends.html （Cam Jackson，Testing / 契约 / 示例架构）
- https://module-federation.io/guide/start/index.html （Module Federation 2.0 概念）
- https://module-federation.io/guide/basic/manifest-snapshot.html （Manifest/Snapshot 契约物与诊断链）
