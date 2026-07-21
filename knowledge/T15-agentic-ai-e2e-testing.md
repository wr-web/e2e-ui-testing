# T15 · Agentic AI 自主 e2e 测试（Stagehand / Shortest / Browserbase 范式）

## 1. 一句话结论

Agentic e2e 的可落地形态不是"全自主 agent 代替脚本"，而是**在同一测试流里按步骤选择确定性等级**：已知路径用代码，不熟/易变路径用自然语言原语（act/extract/observe），长链路才交给 agent；再用动作缓存把 AI 步骤"编译"成可回放步骤，把 token 成本与不确定性压到接近 scripted 测试。

## 2. 核心方法（要点式）

### 2.1 Stagehand（Browserbase）：四原语 + 确定性梯度
- 四个原语对应四个确定性等级，逐级升自主、升成本：
  - `act("click the login button")`：单步自然语言动作（DOM 语义理解 → 定位 → 执行）。
  - `extract(instruction, zodSchema)`：带 schema 的结构化抽取，天然当"语义断言/取数"用。
  - `observe("find submit buttons")`：只看不做的动作发现，可先预览 AI 将执行的动作再决定跑不跑。
  - `agent({ mode: "cua", model: "gemini-2.5-computer-use" }).execute(长任务)`：多步自主执行，接 computer-use 模型。
- **混合编排**：`page.goto()`、登录态准备等用 Playwright 代码；页内操作用 act；二者在同一 page 上交替。
- **auto-caching + self-healing**：AI 动作首次跑通后缓存；后续运行无 LLM 推理直接回放；站点变化导致回放失败时才再调 AI 重定位并回写缓存（"write once, run forever"）。
- 底层走 CDP 引擎（Chromium 系），可本地也可挂 Browserbase 云浏览器。

### 2.2 Shortest（antiwork，基于 Playwright + Claude）：NL 用例即代码
- 用例就是自然语言字符串：`shortest("Login to the app using email and password", { username, password })`。
- **按序编排**：`shortest([step1, step2, ...])` 顺序执行；步骤字符串可当常量复用并 spread 组合（`shortest([loginAsLawyer, ...allAppActions])`）→ 意图级"流程组件"。
- **AI 执行 + 确定性断言分离**：`.after(async ({ page }) => { ... })` 回调在 AI 操作完成后跑普通代码（读 localStorage、查 DB、expect），把"会飘的操作"和"不飘的断言"解耦。
- 生命周期钩子 beforeAll/beforeEach/afterEach/afterAll 保留脚本侧 setup/teardown（如 Clerk 登录、关 page）。
- 配置沿用 Playwright 语境（baseUrl、contextOptions、testPattern、--headless、按行号跑单用例），CI 直接 headless 跑。
- 扩展面：GitHub 2FA（TOTP secret）、Mailosaur 收邮件、自然语言 API 断言。

### 2.3 与传统 scripted 测试对比（工程判断）
| 维度 | scripted（Playwright） | agentic（上述范式） |
|------|------------------------|---------------------|
| 定位 | selector，UI 变即碎 | 语义理解，自适应；有缓存兜底 |
| 可调试性 | 完全确定，trace 可复盘 | act 级可缓存回放；agent 级仍飘 |
| 成本 | 0 推理成本 | 首跑有 LLM 成本，缓存命中后≈0 |
| 适用 | 稳定核心链路、断言密集 | 多变页面、探索性路径、跨站点复用 |
- 结论：二者不是替代关系，是**同一用例内的步骤级分工**。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

1. **步骤分级标注**：核心流程每步标 `code | nl | agent` 三级。默认 code；仅当 selector 维护成本高（频繁改版、文案多变）才降级为 nl；agent 只用于端到端冒烟的"整段跑通验证"。
2. **断言永远用确定性代码**：借鉴 Shortest `.after()`——AI 负责操作，断言用 expect/DB 查询/状态校验（呼应 T11 状态校验思想）。禁止"AI 说成功就算过"。
3. **extract 即语义断言**：`extract("the order total", z.number().positive())` 一步完成取数+schema 校验，比 selector 取文本再解析更抗改版。
4. **observe 做 dry-run 守门**：CI 中先 `observe` 拿到待执行动作清单，diff 上次基线，动作集合突变（如按钮消失）直接失败并给出可读原因，而不是执行到一半报错。
5. **缓存动作=录制的智能升级版**：AI 步骤跑通即固化为确定性步骤，失败自愈并回写——把 T08 的录制回放与 T05 的自愈定位统一到一个机制里。
6. **意图级流程复用**：把"登录律师账号"等高频子流程写成字符串/函数常量，spread 进多个用例，等价于 agentic 版 PageObject（呼应 T02 任务分层）。

## 4. token 效率要点

- **缓存是第一优先级**：设计用例时刻意让 AI 步骤输入（指令文本 + URL 模式）稳定，提高缓存命中率；命中后零推理。
- **先 code 后 AI**：goto、登录态、数据准备全走代码，AI 只看必要页面，减少喂给模型的 step 数。
- **observe 替代试错**：用一次 observe 输出候选动作，避免 act 失败后多轮重试烧 token。
- **extract 带最小 schema**：只要需要的字段，schema 越小输出 token 越少、校验越严。
- agent 模式（CUA）按"整任务"计费步数多，限定在冒烟层，不进高频回归集。

## 5. 可复用清单

- 工具：Stagehand（`@browserbasehq/stagehand`，act/extract/observe/agent + auto-cache）；Shortest（`@antiwork/shortest`，NL 用例 + Playwright）；Browserbase（云浏览器基础设施）。
- 模式：确定性梯度（code→nl→agent）、`.after()` 确定性断言、observe dry-run diff、意图字符串 spread 复用、AI 动作缓存自愈。
- 代码骨架：

```typescript
// 混合编排骨架：code setup + nl act + extract 断言 + deterministic after
await page.goto(baseUrl);                       // code：确定路径
await stagehand.act("click Sign in");           // nl：易变控件
await stagehand.act(`type ${user} into email`);
const { total } = await stagehand.extract(      // extract 即断言
  "extract the order total", z.object({ total: z.number().positive() }));
expect(total).toBeGreaterThan(0);               // deterministic 断言
// CI 守门：const actions = await stagehand.observe(step); diffWithBaseline(actions);
```

## 6. 参考来源

- https://github.com/browserbase/stagehand（README：四原语、auto-caching/self-healing、CDP）
- https://docs.stagehand.dev/v3/first-steps/introduction（Act/Extract/Observe/Agent 定位、CUA agent、repeatable 设计）
- https://github.com/antiwork/shortest（README：NL 用例、chaining、.after()、hooks、2FA/Mailosaur）
