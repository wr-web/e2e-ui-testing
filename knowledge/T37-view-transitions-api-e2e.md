# T37 · View Transitions API e2e

## 1. 一句话结论

View Transition 的本质是"DOM 更新 + 伪元素快照动画"两段式：e2e 用 **`updateCallbackDone`→`ready`→`finished` 三个 promise 将就绪/完成信号钩子化**（addInitScript 一次注入），功能用例默认走 `skipTransition()`/禁动画降级路径断言终态 DOM，专项用例才在 ready→finished 窗口内断言伪元素与截图，全程禁止在 transition 进行中点击。

## 2. 核心方法

### API 生命周期（same-document / SPA）
- `document.startViewTransition(updateCallback)` 触发；返回 `ViewTransition` 对象；`document.activeViewTransition` 可随时取当前实例。
- 三个 promise 即三个断言锚点：
  - `updateCallbackDone`：DOM 更新回调完成 → **功能断言从此刻起可对终态 DOM 进行**；
  - `ready`：伪元素树已创建、动画即将开始 → **视觉/伪元素断言窗口开启**；
  - `finished`：动画结束、新视图可见可交互 → **下一步操作的放行信号**。
- `skipTransition()`：跳过动画但**仍执行 DOM 更新回调** → 功能用例的官方降级路径。
- `waitUntil(promise)`：推迟 finished 与伪元素树销毁（如等新图加载）→ e2e 等待必须容忍该延迟。
- `types`（ViewTransitionTypeSet）+ `:active-view-transition-type()`：按导航类型区分动画，断言 type 标记是否按预期打出。
- 元素级 `element.startViewTransition()`（element-scoped）：同文档并发/嵌套过渡，`view-transition-scope` 隔离子树。

### cross-document（MPA）
- 无 JS 调用入口：同源导航 + 两端 CSS `@view-transition { navigation: auto; }` opt-in 即触发。
- 事件钩子：离页 `pageswap`（PageSwapEvent.viewTransition，含导航类型/目标 history entry）、入页 `pagereveal`（PageRevealEvent.viewTransition）。
- `<link rel="expect">` 阻塞首帧渲染直到关键内容解析完，保证首帧一致 → 也是 e2e 的稳定等待点。

### 伪元素树（仅在 ready→finished 间存在）
- `::view-transition` 顶层 overlay（覆盖一切内容、吞指针事件）→ `::view-transition-group(name)` → `::view-transition-image-pair(name)` → `::view-transition-old(name)`（旧态静态快照）/ `::view-transition-new(name)`（新态活体）。
- `view-transition-name`（每元素唯一）/`-class`（共享样式）/`-scope`（子树隔离）；`:active-view-transition` 匹配进行中状态。
- 自定义动画用 WAAPI 的 `pseudoElement: '::view-transition-new(root)'` 选项。

### 浏览器矩阵（决定断言策略）
- same-doc：Chrome/Edge 111+、Safari 18+、Firefox 144+（Baseline 2025）。
- cross-doc：Chrome/Edge 126+、Safari 18.2+、**Firefox 不支持** → 必须有"无过渡也能完成导航"的降级断言。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

1. **双层用例分离（默认路径 vs 专项路径）**：
   - 主流程功能用例：注入 CSS `::view-transition-* { animation: none !important }` 或 hook 自动 `skipTransition()`，过渡透明化 → 按序点击/输入/断言完全不受动画时序影响，flaky 源头直接消除。
   - 过渡专项用例：单独 project，验证生命周期事件顺序与终态，不混入业务断言。
2. **按序流程插入 VT 检查点的标准剧本**：点击触发控件 → 等 `updateCallbackDone` → 断言新 DOM（web-first）→ 等 `finished` → 再点下一控件。**任何下一步 action 必须等 `finished` 或 `activeViewTransition === null`**，否则点击落在 overlay 上被吞=经典 flaky。
3. **跨页（MPA）按序流程**：点击链接 → 断言离页 `pageswap` 已记录 → 新页 `pagereveal` 中取 `viewTransition.finished` 作为 `waitForURL` 之外的第二就绪信号 → 继续下一控件操作。
4. **降级矩阵成对断言**：reduced-motion（`page.emulateMedia({reducedMotion:'reduce'})`）与 Firefox 引擎下，同一剧本必须仍走通且终态一致——验证 app 的 `if (!document.startViewTransition)` 分支，防止"为动画改坏功能"。
5. **视觉断言窗口化**：要截图伪元素必须在 ready 后、finished 前；确定性做法是在 ready 回调里 `document.getAnimations().forEach(a => a.pause())` 冻结动画再截图，避免时间点漂移。

## 4. token 效率要点

- 生命周期钩子一次注入全局复用（见下 10 行 helper），用例只读 `window.__vt` 结构化日志做单次 evaluate 断言，不需要每步写原生 API。
- 功能用例与动画解耦后，AI 生成用例时**根本不需要知道 VT 存在**——知识集中在 fixture，prompt 不带 API 细节。
- 文档取用：MDN `ViewTransition` 接口页（promise/方法一节即全部断言锚点）+ Chrome 总览页（支持矩阵与触发方式）足够，不必通读 Using 指南长文。
- 断言口诀三行：`updateCallbackDone=DOM 就绪`、`ready=可截图`、`finished=可继续点`。

## 5. 可复用清单

### 生命周期钩子（Playwright addInitScript，app 代码前注入）
```js
await context.addInitScript(() => {
  window.__vt = []; // 有序事件日志：断言"按序"的直接证据
  if (!document.startViewTransition) return;
  const orig = document.startViewTransition.bind(document);
  document.startViewTransition = (cb, opts) => {
    const t = orig(cb, opts);
    window.__vt.push('start');
    t.updateCallbackDone.then(() => window.__vt.push('dom-updated'));
    t.ready.then(() => window.__vt.push('ready'));
    t.finished.then(() => window.__vt.push('finished'));
    return t;
  };
  addEventListener('pageswap', e => window.__vt.push('pageswap:' + !!e.viewTransition));
  addEventListener('pagereveal', e => window.__vt.push('pagereveal:' + !!e.viewTransition));
});
```

### 步骤间放行断言（每步 action 前）
```js
const vtSettled = () => page.evaluate(() =>
  !document.activeViewTransition ||
  document.activeViewTransition.finished.then(() => true));
await expect.poll(vtSettled).toBe(true); // 替代一切 sleep
```

### 三档注入策略（fixture 参数）
| 档位 | 做法 | 用途 |
|------|------|------|
| off | CSS 禁伪元素动画 / hook 内自动 skipTransition() | 主流程功能用例（默认） |
| lifecycle | 仅注入日志 hook，不动动画 | VT 专项：断言 `__vt` 顺序 = start→dom-updated→ready→finished |
| visual | ready 中 pause 所有 animations + `toHaveScreenshot` | 伪元素快照视觉回归 |

### 断言清单
- [ ] `__vt` 顺序正确（含 pageswap/pagereveal 成对、viewTransition 非空）
- [ ] `finished` resolve 前点击被 overlay 吞的行为不触发误断言（反向用例）
- [ ] reduced-motion / 不支持浏览器下同一剧本终态一致
- [ ] `waitUntil` 延迟场景下 e2e 不超时不假绿（轮询 finished 而非固定时长）
- [ ] `types` 标记与 `:active-view-transition-type()` 分支命中预期

## 6. 参考来源

- https://developer.mozilla.org/en-US/docs/Web/API/View_Transition_API （接口/事件/CSS 总览）
- https://developer.mozilla.org/en-US/docs/Web/API/ViewTransition （ready/updateCallbackDone/finished/skipTransition/waitUntil 语义）
- https://developer.chrome.com/docs/web-platform/view-transitions （SPA/MPA 触发方式 + 浏览器支持矩阵）
- 规范：CSS View Transitions Module L1/L2（drafts.csswg.org/css-view-transitions[-2]）
