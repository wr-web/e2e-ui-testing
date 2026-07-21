# T05 自愈定位器与多策略元素定位

## 1. 一句话结论

定位鲁棒性 = 「预防层：按用户感知优先级选主定位器」+「运行期层：候选回退 / 相似度打分自愈」+「闭环层：自愈事件上报并回填代码」，三层缺一不可，自愈只是安全网而非永久修复。

## 2. 核心方法（要点式）

### A. 多策略定位优先级（Playwright 官方梯度）
- 用户面向属性优先：`getByRole`（可访问性角色+名称）→ `getByLabel`/`getByPlaceholder`（表单）→ `getByText`/`getByAltText`/`getByTitle`。
- 显式契约次之：`getByTestId`（`data-testid`，可用 `testIdAttribute` 自定义）——最抗重构，但不反映用户感知。
- CSS/XPath 垫底：绑定 DOM 结构，`nth-child` 长链是典型反模式。
- Locator 惰性求值：每次动作重新解析，天然抗 re-render，无 stale element。
- 组合与收敛：`filter({hasText/has/hasNot})` 链式过滤、`and()` 取交、`or()` 取候选并集、`first/last/nth` 慎用。
- Strict mode：多匹配即抛错——把"定位歧义"提前变成显式失败，而非点错控件。
- Shadow DOM 默认穿透（XPath 除外）。

### B. 自愈定位（Healenium 机制）
- 代理包装：`SelfHealingDriver.create(delegate)` 包裹原生 WebDriver，对测试代码零侵入（仍用 `By`/`@FindBy`）。
- 触发点：仅在 `NoSuchElementException` 时介入，正常路径零开销。
- 打分匹配：后端（hlm-backend）存储历史 locator + 页面快照；失败时用 ML 相似度算法在当前页面对候选元素打分。
- 两个关键旋钮：`score-cap`（匹配置信阈值，如 0.5，低于则不自愈）与 `recovery-tries`（提议的治愈 locator 数量）。
- 开关治理：`heal-enabled` 全局开关（支持 `-D` 按运行关闭）；`@DisableHealing` 标注"元素不应存在"等负向断言方法。
- 闭环：报告含被修控件截图；IDE 插件一键把治愈 locator 回填代码库；支持并行、iframe、Appium 移动端。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **三层防御模型**直接套用到多步任务流：
  1. 预防：每个操作步骤一个主定位器，按 A 节梯度选取；禁止 nth-child 长链。
  2. 运行期：主定位器失败 → 候选回退（`or()`/备选列表）→ 相似度自愈；步骤继续执行不中断流程。
  3. 闭环：自愈事件进报告 + 定期回填代码；把"自愈率"作为测试债指标监控。
- **CI 双模式**：日常跑 `heal-enabled=true` 保绿；质量门禁跑 `heal-enabled=false` 区分"测试坏了"与"产品变了"。
- **负向断言必须禁自愈**：否则"按钮已消失"类断言会被自愈"找回来"造成假阴性。
- **Strict mode 当步骤护栏**：按序点击时多匹配立即失败，防止在第 N 步点错同名控件污染后续步骤。
- 自愈阈值（score-cap）宁高勿低：核心流程上误点错误控件的代价 > 用例失败重跑的代价。

## 4. token 效率要点

- 自愈省的是"整套重跑"：一次运行期治愈的边际成本远低于 flaky 触发的整 suite 重跑。
- 主定位器走 test-id/role，无需给 LLM 喂 DOM 快照；AI/ML 只在失败回退路径介入，不进热路径。
- locator 惰性求值省掉 stale-element 重试风暴产生的冗余日志/截图。
- 自愈后端有 infra 成本：只给"稳定但频繁改版"的核心流程启用，边缘页面不挂。

## 5. 可复用清单

- **定位器优先级阶梯**：role/label > text/alt/title > test-id > CSS/XPath（仅兜底）。
- **回退链骨架**：`primary.or(fallback1).or(fallback2).first()` + strict 断言 `toHaveCount(1)`。
- **Healenium 配置基线**：`heal-enabled=true / score-cap=0.5 / recovery-tries=1`；负向断言加 `@DisableHealing`。
- **治理动作**：CI 门禁关自愈跑一次；每周回填治愈 locator；报表跟踪 heal-rate。
- **工具**：Playwright locator 组合子（filter/and/or）、Healenium（web/backend/idea 三件套）。

## 6. 参考来源

- https://playwright.dev/docs/locators
- https://github.com/healenium/healenium-web（README：SelfHealingDriver 用法与配置项）
- https://healenium.io/（How it works：运行时替换 broken locator、ML 页面变更识别、报告与 IDE 回填）
