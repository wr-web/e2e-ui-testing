# T29 · 无障碍优先 e2e 流水线（axe-core × Playwright）

## 1. 一句话结论

把 `@axe-core/playwright` 的 `AxeBuilder` 扫描作为"一等断言"嵌入任务流每一步（操作→就绪等待→作用域扫描→按 tag/impact 分级断言），已知问题用"违规指纹快照"做回归基线，即可在 CI 建立 WCAG 2.2 A/AA 自动化合规门禁，同时反哺元素定位鲁棒性。

## 2. 核心方法（要点式）

- **AxeBuilder API 四件套**：`analyze()` 扫当前 DOM 状态；`include(sel)`/`exclude(sel)` 限定作用域；`withTags([...])` 按 WCAG 版本/级别过滤规则；`disableRules([id])` 按规则 ID 豁免。
- **WCAG tag 分层**：`wcag2a/wcag2aa`（2.0 A/AA）、`wcag21a/wcag21aa`（2.1）、`wcag22aa`（2.2，如 `target-size` 触控目标 24px，**默认禁用需显式开启**）；另有 `best-practice`（landmark/heading-order/region/tabindex）与 AAA 级（默认禁用）。
- **规则严重度**：每条违规带 `impact`（critical/serious/moderate/minor）与 issue type（`failure` 确证 / `needs review` 待人工复核），可据此分级门禁。
- **axe 4.12 规则集**：~100 条，映射 W3C ACT Rules；高频命中类：color-contrast、label/button-name/link-name（可访问名）、aria-* 系列、duplicate-id-aria、landmark 唯一性、heading-order。
- **已知问题三策略（按粒度递增）**：
  1. `exclude(sel)` —— 慎用：连子孙一起排除且屏蔽所有规则；
  2. `disableRules([id])` —— 规则级豁免，适合存量大面积违规；
  3. **违规指纹快照** —— 只取 `{rule: violation.id, targets: nodes.map(n=>n.target)}` 序列化后 `toMatchSnapshot()`，允许存量不增；**禁止**快照整个 violations 数组（含 HTML 片段，脆）。
- **共享配置 fixture**：`makeAxeBuilder` 自定义 fixture 预置 `withTags`+`exclude`，各测试可叠加 `.include()`，保证门禁口径一致。
- **报告**：`testInfo.attach('accessibility-scan-results', {body: JSON.stringify(全量结果), contentType:'application/json'})`，含 passes/incomplete 便于调试漏扫。
- **时机铁律**：交互后必须先 `locator.waitFor()` 等 UI 到目标态再 `analyze()`，否则扫到中间态漏报/误报。
- **边界共识**：自动化仅覆盖可机检问题（约 30~50% WCAG），需配 Accessibility Insights 手动走查 + 包容性用户测试。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **步骤级 a11y 断言**：在"点击→输入→选择→断言"序列的每个里程碑（弹窗打开、菜单展开、表单提交后），就地做一次 `include()` 作用域扫描——与现有里程碑断言同点位，零额外导航成本。
- **双断言同点位**：功能断言（`expect(locator).toBeVisible()`）与 a11y 断言（`expect(violations).toEqual([])`）共用同一就绪信号（waitFor），不引入新等待。
- **定位鲁棒性反哺**：axe 的 name/role/label 规则与 `getByRole()` 定位器同源——通过 a11y 门禁的页面天然可被语义化定位器稳定命中，a11y 债务 = 测试脆弱度信号。
- **分级门禁**：critical/serious → 测试 fail 阻断合并；moderate/minor + needs review → 收集进报告告警不阻断；避免一刀切导致存量项目无法接入。
- **键盘流补充**：axe 不覆盖焦点顺序/键盘可达全部问题，核心流程加一条纯键盘路径（Tab 序 + Enter/Esc 操作）用例，配合 `focus-order-semantics` 实验规则。

## 4. token 效率要点

- 每步只 `include()` 当前交互容器（modal/flyout/panel），不整页重扫；扫描结果只在断言失败或指纹漂移时 attach 全量 JSON（retain-on-failure 思路）。
- `withTags` 精确圈定规则集，减少 needs-review 噪音；指纹快照仅两行 JSON/违规，diff 极小。
- 复用现有流程测试的 page/fixture，不另起 a11y 专属测试文件，省 setup 与浏览器开销。

## 5. 可复用清单

- 工具：`@axe-core/playwright`、axe-core 规则目录（dequeuniversity.com/rules/axe/4.12/<id>）、Accessibility Insights for Web（手动补充）。
- 模式：makeAxeBuilder fixture、违规指纹快照、impact 分级门禁、步骤级 include 扫描。
- 代码骨架（fixture + 指纹）：

```ts
// axe-test.ts
import { test as base } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
export const test = base.extend<{ makeAxeBuilder: () => AxeBuilder }>({
  makeAxeBuilder: async ({ page }, use) => {
    await use(() => new AxeBuilder({ page })
      .withTags(['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa','best-practice']));
  },
});
export { expect } from '@playwright/test';

// 指纹函数（已知问题基线）
const fingerprints = (r) => JSON.stringify(
  r.violations.map(v => ({ rule: v.id, targets: v.nodes.map(n => n.target) })), null, 2);

// 步骤级断言示例
await page.getByRole('button', { name: 'Navigation Menu' }).click();
await page.locator('#nav-flyout').waitFor();              // 就绪信号先行
const r = await makeAxeBuilder().include('#nav-flyout').analyze();
expect(r.violations.filter(v => ['critical','serious'].includes(v.impact))).toEqual([]);
expect(fingerprints(r)).toMatchSnapshot();                // 存量不增
```

## 6. 参考来源

- Playwright 官方文档 · Accessibility testing：https://playwright.dev/docs/accessibility-testing
- axe-core 规则描述（4.12，含 tag/impact/ACT 映射）：https://github.com/dequelabs/axe-core/blob/develop/doc/rule-descriptions.md
- @axe-core/playwright（npm）：https://npmjs.org/@axe-core/playwright（README raw 本次抓取失败，API 已由 Playwright 文档覆盖）
