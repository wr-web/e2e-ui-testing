# T12 · 视觉回归测试与 AI 图像 diff：低成本高信号的方案

## 1. 一句话结论

用"像素 diff 守门 + AI/VLM 语义裁决"的两级漏斗：确定性像素对比零成本拦截 90% 情况，仅对超阈值 diff 调视觉 AI 判"是人眼可见的有意义回归还是渲染噪声"，从而在低成本下拿到高信号。

## 2. 核心方法

### 像素级基线对比（Playwright 原生）
- `expect(page).toHaveScreenshot()`：首次运行连拍至两张连续截图一致才存基线（内建消抖）；基线按 `浏览器-平台` 分文件命名。
- pixelmatch 算法；调参 `maxDiffPixels` / `maxDiffPixelRatio` / `threshold`，可在 config 的 `expect.toHaveScreenshot` 全局设定。
- `stylePath` 注入截图专用 CSS 隐藏动态/易变元素（iframe、广告、时间戳）；`--update-snapshots` 走代码评审更新基线；快照目录必须入库。
- 非图像快照：`toMatchSnapshot()` 比文本/二进制，成本更低、信号更稳，优先于截图。
- 硬约束：渲染随 OS/GPU/电量/headless 模式变化，基线必须与生成环境同构（Docker 固定镜像）。

### OSS 自托管流水线（Lost Pixel 模式）
- 开源替代 Percy/Chromatic/Applitools：`generateOnly + failOnDifference` 纯 OSS 模式，GitHub Action 一步接入，零 SaaS 费用。
- 四类截图源：storybookShots / ladleShots / pageShots（给路径清单）/ customShots（Playwright 跑完功能流程后 `page.screenshot` 落目录）→ 视觉检查可直接挂在已有 e2e 流程尾部。
- 工程化特性：敏感度阈值、flaky 重试、区域 mask、截图前执行任意 JS 降抖（停动画/置固定数据）、多浏览器多断点并行。
- 警示：lost-pixel 仓库 2026-04 已归档（团队并入 Figma），选型需评估维护性；同思路可换 reg-suit / Argos 或纯 Playwright 自建。

### AI 图像 diff（高信号层）
- 像素对比痛点：报出大量"人眼不可见/无意义"的 diff（抗锯齿、亚像素、字体渲染）→ 误报淹没真回归。
- Visual AI 思路：CV 模型模拟人眼感知，只报"人类会注意且影响体验"的变化；支持 match level（严格/布局/内容/仅区域）按场景降敏感度。
- 落地替代：不购 SaaS，可用多模态模型（如 glm-5v-turbo / grok-4.5）做 diff 裁决——输入基线+现状+diff 图，问"是否存在用户可见的布局破损/元素缺失/重叠"，输出 pass/fail+理由。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **视觉断言只放里程碑**：在任务流的关键步骤（登录后首页、提交后结果页）加 `toHaveScreenshot`，不要每步都截图——截图是最贵的断言。
- **先功能后视觉**：同一 page 上先跑 DOM 断言（文本/状态），失败即短路；视觉对比放最后用例尾部，避免功能错误浪费图像对比。
- **mask 掉非受控区**：时间、头像、推荐位、轮播图用 `stylePath`/mask 排除，否则阈值再宽也 flaky。
- **基线治理 = 代码治理**：快照入库、更新走 PR 评审、`--update-snapshots` 只允许显式触发，防止"随手更新基线掩盖真 bug"。
- **diff 报告三件套**：CI 产物固定产出 expected/actual/diff 三张图，AI 裁决结论写入报告，人工只看 AI 判 fail 的条目。

## 4. token 效率要点

- 两级漏斗：像素 diff（0 token）先过滤，仅超阈值条目送 VLM（每次 1~3 张图 + 一句封闭问题）。
- VLM 提问要封闭且带判定标准（"是否有布局破损/元素缺失/文字截断？答 pass/fail+一行理由"），禁止开放式描述。
- 元素级截图优先于全页：只截被测容器，图更小、diff 更聚焦、VLM 输入更省。
- 文本能断言的绝不用图像：`toMatchSnapshot` 比文本的成本远低于截图+图像 diff。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

```ts
// playwright.config.ts：全局阈值 + 消抖样式
export default defineConfig({
  expect: { toHaveScreenshot: { maxDiffPixelRatio: 0.01, stylePath: './screenshot.css' } },
});

// 里程碑视觉断言（元素级）
await expect(page.getByRole('main')).toHaveScreenshot('after-submit.png');
```

- 两级漏斗伪码：`pixelDiff > threshold ? vlmJudge(baseline, actual, diff) : pass`。
- 工具栈：Playwright toHaveScreenshot（自建）/ lost-pixel OSS 模式（注意已归档）/ reg-suit、Argos（活跃 OSS）/ Applitools Eyes（商业 Visual AI）。
- CI：Docker 固定镜像跑基线；快照目录入 git；diff 三件套传 artifact。

## 6. 参考来源

- Playwright Visual comparisons 文档：https://playwright.dev/docs/test-snapshots
- Lost Pixel（OSS，已归档）：https://github.com/lost-pixel/lost-pixel
- Applitools《What is Visual AI?》：https://applitools.com/blog/visual-ai/
