# T35 国际化/本地化自动化 e2e（i18n/l10n）

## 一句话结论
i18n e2e 的最优解是"黄金流程 × locale 矩阵"的乘法裁剪：用 pseudo-locale 做最便宜的翻译/截断门禁，真实 locale 只跑 1~3 条主流程，格式断言一律以 Intl API 为 oracle 而非硬编码字符串。

## 核心方法（要点式）

### locale 矩阵（Playwright 原生能力）
- `use: { locale: 'de-DE', timezoneId: 'Europe/Berlin' }`：影响 `Accept-Language`、`navigator.language`、Intl 输出；只改浏览器，不改 runner（runner 时区用 `TZ` 环境变量）。
- 用 `projects` 做矩阵：同一套 spec × N 个 locale project，天然复用分片/重试/trace 基建；单测内可用 `test.use({ locale })` 覆盖。
- locale 与 timezoneId 必须配对（de-DE ↔ Europe/Berlin），否则日期断言出现混合口径。

### pseudo-localization 门禁（零翻译资产、最早信号）
- FormatJS `--pseudo-locale`（需 `--ast`）五种：`en-XA` 加音标+扩长（暴露未走 i18n 的硬编码串——凡渲染文本无 `[...]` 包裹/无音标即漏翻）、`en-XB` 单向翻转（模拟 RTL 序）、`xx-LS` 追加 ~25 字符长 S（长度压力）、`xx-AC` 全大写、`xx-HA` 前缀。
- 关键工程参数：德语/芬兰语等较英语长 ~30%，pseudo 扩长正好模拟；e2e 在 en-XA 下跑主流程并断言无 overflow 即可替代大部分真实语言截断测试。
- `formatjs verify --source-locale en --missing-keys --structural-equality --extra-keys`：CI 静态门禁，先于 e2e 拦截缺 key/ICU 结构破坏/废弃 key，e2e 不承担这类检查。

### ICU MessageFormat 参数覆盖
- plural/select 分支按参数值枚举测试值（如 count=0/1/2/5 覆盖 one/other 与阿拉伯语六类复数），参数矩阵只打在 1 个组件级页面，不乘进流程测试。
- 翻译文件先 `compile --ast` 验证可格式化，e2e 只验证"渲染结果含插值后的值"。

### RTL 布局校验
- 切换只在 `<html dir="rtl">`；flex/grid 自动翻转，物理属性（float/margin-left）不翻 → 断言点。
- 高频缺陷清单（来自 RTL Styling 101）：截断方向错（应 `dir="auto"`）、按钮无 min-width 被短译文压扁、letter-spacing/word-break 破坏阿拉伯连写、line-height 裁掉音符、双向图标未镜像（面包屑箭头/发送/返回，播放键除外）、横向滚动条出现。
- 断言语法：`expect(page.locator('html')).toHaveAttribute('dir','rtl')` + 关键组件成对视觉快照（LTR/RTL 双基线）+ `document.dir` 下 `scrollWidth ≤ clientWidth`。

### 日期/货币/数字断言
- 禁止硬编码 `"1.234,56 €"`；测试内用 `new Intl.NumberFormat('de-DE',{style:'currency',currency:'EUR'}).format(1234.56)` 计算期望值再比对 UI 文本——oracle 与浏览器同引擎，天然正确。
- 相对时间（"3 天前"）用 Playwright Clock 固定 now 后再断言，避免跨时区 flaky。

## 对"按序操作 UI 控件核心流程测试"的落地启示
1. **不复制流程**：主流程 spec 保持单一来源，locale 由 project 注入；流程步骤本身零改动。
2. **步骤级轻量断言增强**：每步操作后附 3 条廉价断言——关键文案非 message-id/非源语言、无文本溢出、`dir` 属性正确；失败定位到步骤而非整流程。
3. **元素定位器免疫 locale**：一律 role/test-id 定位，禁止 `getByText('Submit')` 这类随译文漂移的定位；这本身就是 i18n 测试对定位策略的强制红利。
4. **分层拦截**：缺 key/ICU 破坏 → formatjs verify（静态，秒级）；硬编码串/截断 → en-XA pseudo 流程（分钟级）；真实语言正确性 → 2~3 个高价值 locale 全流程（按需/nightly）。
5. RTL 作为独立 project 而非独立 spec：同一流程在 ar 下跑一遍，断言 `dir`+关键组件镜像+无横向滚动即可。

## token 效率要点
- pseudo-locale 单 locale 覆盖"漏翻+截断+RTL 序"三类问题，替代 N 个真实 locale 的大部分检查 → 矩阵从 N×M 压到 1×M + n×1。
- 真实 locale 只跑黄金流程（1~3 条），其余 spec 锁在默认 locale，CI 成本线性可控。
- Intl-oracle 断言消除 per-locale 期望串维护表（黄金表随语言数线性膨胀）。
- 静态 verify 前置，e2e 失败清单里不再混入翻译缺失噪声，降低 triage token。
- locale project 共享 storageState 与 webServer，认证/启动成本不随语言数翻倍。

## 可复用清单
- **工具**：Playwright `locale`/`timezoneId`/projects/Clock；`@formatjs/cli`（extract/compile/verify/pseudo-locale）；i18next 生态对应 `i18next-parser`；RTLCSS、PostCSS Logical（构建期翻转兜底）。
- **模式**：locale-project 矩阵；pseudo-locale 门禁；ICU 参数矩阵；LTR/RTL 成对快照；Intl-oracle 断言；formatjs verify 静态前置。
- **代码骨架**：
```ts
// playwright.config.ts —— locale 矩阵
projects: [
  { name: 'en', use: { locale: 'en-US', timezoneId: 'America/New_York' } },
  { name: 'de', use: { locale: 'de-DE', timezoneId: 'Europe/Berlin' } },
  { name: 'ar', use: { locale: 'ar-SA', timezoneId: 'Asia/Riyadh' } },
  { name: 'pseudo', use: { locale: 'en-XA' } }, // 配合构建期注入 pseudo 包
]
// 步骤级溢出断言 helper
const noOverflow = (l: Locator) =>
  expect(l).toEvaluate(el => el.scrollWidth <= el.clientWidth + 1);
// Intl-oracle 断言
const expected = new Intl.NumberFormat('de-DE', { style: 'currency', currency: 'EUR' }).format(1234.5);
await expect(page.getByTestId('price')).toHaveText(expected);
// CI 静态门禁
// formatjs verify "lang/*.json" --source-locale en --missing-keys --structural-equality --extra-keys
// formatjs compile lang/en.json --ast --pseudo-locale en-XA --out-file lang/en-XA.json
```

## 参考来源
- https://playwright.dev/docs/emulation （locale/timezone 仿真、projects）
- https://formatjs.github.io/docs/tooling/cli （verify 三开关、5 种 pseudo-locale、compile --ast）
- https://rtlstyling.com/posts/rtl-styling （RTL 高频缺陷、CSS 逻辑属性、双向图标规则）
