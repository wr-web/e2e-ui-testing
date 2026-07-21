# T01 · Playwright 现代最佳实践

## 1. 一句话结论
用「语义化 locator + auto-waiting + web-first 断言」写只依赖用户可见行为的测试，用 codegen 生成初稿、trace viewer 在 CI 首次重试时留证，即可获得低 flaky、可调试的按序控件操作测试。

## 2. 核心方法（要点式）

### 2.1 测试哲学
- 只测用户可见行为：不依赖函数名、CSS class、DOM 结构等实现细节。
- 测试隔离：每用例独立 localStorage/cookie/数据；登录等公共前置放 `beforeEach` 或 setup project（复用 storage state，只登录一次）。
- 不测第三方：用 `page.route()` mock 外部接口，保证确定性。

### 2.2 Auto-waiting（动作可行性检查）
- 所有动作（click/fill/select…）执行前自动等待 actionability：attached → visible → stable（非动画中）→ enabled → receives events（不被遮挡）；fill 额外等 editable。
- 超时未满足即抛错并附 actionability 日志 → 不需要手写 sleep/waitFor。

### 2.3 Locator 策略（优先级）
1. `getByRole(role, { name })` —— 首选，对齐 accessibility tree；
2. `getByLabel` / `getByPlaceholder` / `getByText` —— 表单与文案；
3. `getByTestId` —— 无语义元素兜底（显式契约）；
4. 避免 XPath / CSS class 选择器（DOM 变动即碎）。
- 链式 + 过滤缩小范围：`page.getByRole('listitem').filter({ hasText: 'X' }).getByRole('button', { name: 'Add' })`。
- 严格模式：locator 匹配 >1 个元素即报错，迫使定位唯一。

### 2.4 Web-first 断言
- `await expect(locator).toBeVisible() / toHaveText() / toHaveValue()`：自动重试直到条件满足或超时。
- 反例：`expect(await loc.isVisible()).toBe(true)` —— 不等待、立即判死，flaky 之源。
- `expect.soft(...)`：收集多个断言失败而不中断后续步骤。

### 2.5 Trace viewer（CI 调试核心）
- 配置 `retries: 1, use: { trace: 'on-first-retry' }`（或 `retain-on-failure`）：失败重试时录 trace，成功即删，性能开销最小。
- trace.zip 内含：每动作的 Before/Action/After DOM 快照、点击位置高亮、action 耗时、网络请求、console、源码行映射。
- 打开方式：`npx playwright show-trace trace.zip`；或拖入 trace.playwright.dev（纯本地 PWA，可传远程 URL）。
- 不建议 `trace: 'on'` 全程录（重）；本地调试用 `--trace on` 或 UI Mode。

### 2.6 Codegen（录制生成）
- `npx playwright codegen <url>`：浏览器操作 → 实时生成代码，自动挑最优 locator（role > text > test-id），多匹配时自动细化保证唯一。
- 工具栏可录断言：assert visibility / text / value。
- `npx playwright codegen --save-storage=auth.json` 录登录态；`--load-storage=auth.json` 带态续录。
- VS Code 扩展：Record new / Record at cursor（在已有用例中间插入录制）/ Pick locator。
- 仿真：`--viewport-size`、`--device="iPhone 13"`、`--color-scheme=dark`、`--timezone/--geolocation/--lang`。

## 3. 对「按序操作 UI 控件的核心流程测试」的落地启示
- 步骤编排：每一步 = `locator.动作()` + 紧跟 `await expect(...)` web-first 断言；断言即等待，步骤间天然同步，无需 sleep。
- 每步断言选「下一步操作的前提条件」（如按钮 enabled、弹窗 visible），失败即定位到具体步骤。
- 长流程用 `test.step('填写表单', async () => {...})` 分段（报告与 trace 中按 step 聚合）。
- 登录等公共前置抽为 setup project 存 storage state，核心流程用例从已登录态开始，缩短用例、隔离副作用。
- CI 失败定位闭环：`retries:1 + trace:'on-first-retry'` → HTML report 点 trace → 看失败步骤的 DOM 快照与 actionability 日志（等的是哪个控件、卡在哪个检查）。
- 新流程冷启动：codegen 录一遍 → 手工重构为 getByRole/链式过滤 → 补每步断言。

## 4. Token 效率要点
- 官方 docs 单页信息密度高，3 页（best-practices / trace-viewer / codegen）已覆盖任务四关键词；actionability 细节在 best-practices 中有摘要，不必再取第 4 页。
- 录代码骨架只留最小可运行片段（去注释、合并配置）。
- codegen 生成代码本身是低 token 的用例来源：机器生成 + 人工微改，胜过从零手写。

## 5. 可复用清单

### 5.1 工具
- `npx playwright codegen [--save-storage=auth.json] <url>` —— 录制/挑 locator/录断言。
- `npx playwright test --trace on` / `npx playwright show-trace <zip>` / trace.playwright.dev。
- `npx playwright test --debug`、UI Mode（`--ui`）、VS Code 扩展。
- ESLint 规则 `@typescript-eslint/no-floating-promises` 防漏 await。

### 5.2 配置骨架（playwright.config.ts）
```ts
export default defineConfig({
  retries: process.env.CI ? 1 : 0,
  use: {
    baseURL: 'https://app.example.com',
    trace: 'on-first-retry',        // CI 留证最小开销
    testIdAttribute: 'data-testid',
  },
  projects: [
    { name: 'setup', testMatch: /auth\.setup\.ts/ },
    { name: 'chromium', use: { ...devices['Desktop Chrome'],
        storageState: 'auth.json' }, dependencies: ['setup'] },
  ],
});
```

### 5.3 按序操作 + 每步断言骨架
```ts
test('下单核心流程', async ({ page }) => {
  await test.step('搜索商品', async () => {
    await page.goto('/'); 
    await page.getByRole('searchbox', { name: '搜索' }).fill('耳机');
    await page.getByRole('button', { name: '提交' }).click();
    await expect(page.getByRole('listitem').first()).toBeVisible();
  });
  await test.step('加入购物车', async () => {
    await page.getByRole('listitem').filter({ hasText: '耳机 X' })
      .getByRole('button', { name: '加入购物车' }).click();
    await expect(page.getByTestId('cart-badge')).toHaveText('1');
  });
  await test.step('结算', async () => {
    await page.getByRole('link', { name: '去结算' }).click();
    await expect(page).toHaveURL(/checkout/);
    await page.getByRole('button', { name: '提交订单' }).click();
    await expect(page.getByText('下单成功')).toBeVisible();
  });
});
```

## 6. 参考来源
- https://playwright.dev/docs/best-practices
- https://playwright.dev/docs/trace-viewer
- https://playwright.dev/docs/codegen
- （延伸，未取）/docs/actionability、/docs/locators、/docs/test-assertions
