# T02 · 任务流编排：POM vs Screenplay vs 任务流 DSL

## 1. 一句话结论

多控件按序操作的核心流程测试，最佳结构是"三层编排"：原子交互（Click/Fill）→ 业务任务（Task/页对象方法）→ 场景（spec）；POM 按"UI 位置"组织、Screenplay 按"角色行为"组织、DSL 只做顶层薄封装，三者是层级关系而非互斥选择。

## 2. 核心方法（要点式）

### POM（Page Object Model）
- 本质：用应用级 API 包住页面/页面片段，隐藏 HTML 控件细节；规则——"人能做/看到什么，页对象就暴露什么"（Fowler）。
- 按"用户视角的重要元素"建模，不是一页一个对象（panel object 更准确）；导航方法返回新页对象或基础类型。
- 页对象内不放断言（Fowler 与 Selenium 共识）；例外：校验页面不变量（invariant）的断言可以放。
- Playwright 官方形态：class 持有 `readonly locator` 属性 + 流程方法（如 `getStarted()` = click + expect visible），选择器集中一处 → 易写易维护。

### Screenplay（Serenity/JS）
- 五元素：Actor（角色）、Ability（对集成库的薄封装，如 BrowseTheWeb/CallAnApi）、Interaction（低级原子操作命令对象）、Task（有业务语义的活动序列，可参数化复用）、Question（声明式取数，配 Ensure.that 断言）。
- 入口统一：`actor.attemptsTo(task1, task2, ...)` 串行执行，Promise 失败即拒。
- 分层抽象：目标(goal) → 任务(task) → 交互(interaction)，场景用领域语言书写，业务方直接可读。
- 可移植：Ability 标准化 API，同一套 task 可跑在 Playwright/WebdriverIO/API 上。

### 任务流 DSL
- Fowler：若用 Cucumber/内部 DSL，DSL 应作为薄层架在页对象之上（parser → page object 调用），不含定位逻辑。
- 内部 DSL 形态：fluent chain / step 函数表，把 task 再包装成 Given-When-Then 或 YAML/JSON 步骤序列。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- 推荐三层骨架（可直接落地到 Playwright）：
  1. **原子层**：locator + 单控件操作（框架自带 Click/Fill/Select）。
  2. **任务层**：`loginAs(user)`、`addToCart(sku)`、`checkout(payment)` 等业务步骤函数/页对象方法；每个任务末尾放"步骤级断言"（如登录后头像可见），失败即定位到业务步骤。
  3. **场景层**：spec 只做任务编排 + 业务结果断言（web-first expect），不出现任何选择器。
- 选型决策：
  - 小套件/单接口/流程短 → 纯 POM 足够，成本最低。
  - 多角色、多接口（UI+API）、长流程、需业务可读报告 → Screenplay。
  - 非技术人员要写/读用例，或要从需求文档生成用例 → 顶层再叠 DSL（Gherkin 或自研 YAML 步骤）。
- 失败定位：任务名即业务步骤名，报错堆栈/报告直接映射到"哪一步业务操作挂了"，比裸 locator 报错定位快一个量级。
- 每步断言的放置规则：步骤不变量断言进任务层（如 Fowler 的 invariant 例外），业务结果断言留场景层——避免任务层臃肿又保证逐步有信号。

## 4. token 效率要点

- 给 AI 生成用例时，只把**任务层 API 签名**（函数名+参数）喂给模型，不喂 locator/DOM 细节——上下文最小、生成即组合任务，token 省且正确率高。
- 场景 = 任务组合，单场景新增 token 消耗 ≈ 任务个数 × 一行调用，远低于逐控件脚本。
- 任务层集中管理选择器：UI 变更时 AI 只需重生成 1 个任务而非 N 个场景，维护 token 同样省。
- Screenplay 报告自带业务语言步骤，失败分析时无需再让模型"翻译"原始堆栈。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 工具：Playwright Test（POM）、Serenity/JS（Screenplay，`@serenity-js/playwright-test`）、Cucumber（DSL 薄层）。
- 模式：三层编排（原子→任务→场景）；断言分层（不变量进任务、结果留场景）；导航返回新页对象。
- Playwright POM 骨架：
  ```ts
  export class CheckoutPage {
    readonly placeOrderBtn: Locator;
    constructor(readonly page: Page) {
      this.placeOrderBtn = page.getByRole('button', { name: 'Place order' });
    }
    async placeOrder() {                       // 任务层：操作+步骤断言
      await this.placeOrderBtn.click();
      await expect(this.page.getByText('Order confirmed')).toBeVisible();
    }
  }
  ```
- 任务函数骨架（无类轻量版）：
  ```ts
  export const loginAs = (page: Page) => async (u: User) => {
    await page.getByLabel('Email').fill(u.email);
    await page.getByLabel('Password').fill(u.pwd);
    await page.getByRole('button', { name: 'Sign in' }).click();
    await expect(page.getByTestId('avatar')).toBeVisible();  // 步骤断言
  };
  ```
- Serenity Task 骨架：`Task.where('#actor logs in', Enter.theValue(u.email).into(LoginForm.email), Click.on(LoginForm.submit), Ensure.that(...))`。

## 6. 参考来源

- Playwright 官方 POM 文档：https://playwright.dev/docs/pom
- Serenity/JS Screenplay Pattern 手册：https://serenity-js.org/handbook/design/screenplay-pattern/
- Martin Fowler, "PageObject" (2013)：https://martinfowler.com/bliki/PageObject.html
