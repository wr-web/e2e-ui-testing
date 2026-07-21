# T39 现代 HTML 声明式 API e2e（Popover / Dialog / Invoker）

## 1. 一句话结论

声明式交互属性（`popovertarget` / `command`+`commandfor` / `appearance: base-select`）把"按钮→目标控件"关系写进 HTML，e2e 应以 **`[commandfor]`/`[popovertarget]` 作语义定位钩子 + `ToggleEvent`/`close`/`command` 事件作步进锚点 + `:popover-open`/`[open]`/`::backdrop` 作状态断言**，并为 Chrome-only 能力建 feature-detect 降级对。

## 2. 核心方法

### A. Popover API（Baseline 2025，全浏览器可用）
- 三态：`popover="auto"`（light dismiss：点外部/Esc 关，同时只开一个）、`hint`、`manual`（只能显式关，无 light dismiss）。
- 声明式触发：`<button popovertarget="id" popovertargetaction="show|hide|toggle">`，零 JS；JS 对偶 `showPopover()/hidePopover()/togglePopover()`。
- 事件锚点：`beforetoggle`（**可取消**，`event.cancelable`，用于负向路径）、`toggle`，`ToggleEvent.oldState/newState ∈ {closed, open}`。
- 渲染特征：popover 进 **top layer**（天然盖过一切 z-index），`:popover-open` 伪类仅在打开态匹配；`::backdrop` 可样式化背后内容。
- 恒非模态：popover 不使页面 inert；要模态用 `<dialog>`（`<dialog popover>` 合法组合两者）。
- 更新增：interest invokers（`interestfor` + `interest/loseinterest` 事件 + `interest-delay-*` CSS）支持 hover/focus 无 JS 触发。

### B. Invoker Commands API（`command`/`commandfor`，Chrome 135+，Chrome-only）
- 全面取代 `popovertarget*`：`commandfor="id"` 指目标，`command` 取内置值。
- 内置命令→JS 映射：`show-popover`/`hide-popover`/`toggle-popover`（同 popover 三方法）、`show-modal`（`dialog.showModal()`）、`close`（`dialog.close()`）。
- 浏览器自动管理 a11y：`aria-expanded`、`aria-details` 关系 + 焦点管理，无需手写——**断言 aria 属性即验证浏览器行为而非应用代码**。
- dialog 确认流：点击 `command="close" value="delete"` 按钮 → dialog 派 `close` 事件且 `returnValue === 'delete'`——单个 close 监听器区分多按钮意图。
- 自定义命令：`command="--rotate-x"` 在目标元素派 `command` 事件（`event.command` 取值），内置逻辑不介入——组件级 HTML API。
- Shadow DOM：`commandfor` 是 ID 引用**不能跨 shadow root**；须用 JS 属性 `.commandForElement = el`，测试走 JS 路径验证。

### C. 可定制 `<select>`（`appearance: base-select`，Chrome 135 首发）
- 开关：`select, ::picker(select) { appearance: base-select }`——同时改 HTML 解析器（option 可含富 HTML：svg/img/span）与渲染内部结构。
- 结构：选项列表 = `::picker(select)` 伪元素，**打开时进 top layer（行为同 popover）**，用 `anchor()` 定位；`<selectedcontent>` 元素镜像当前选中项内容。
- JS 接口零变化：`select.value` / `change` 事件不变，Playwright `selectOption()` 照旧可用。
- 坑：富内容 option 若**无 `value` 属性**，选中字符串的解析逻辑已变；旧浏览器静默丢弃 option 内 svg/img——同一 HTML 双渲染结果。
- 代价：不再溢出浏览器窗格、不触发移动端原生选择器、宽度不再随最长 option。

### D. 兼容性矩阵（测试前必查）
| 能力 | 状态 | feature-detect |
|------|------|----------------|
| popover 全家族 | Baseline 2025 | `'popover' in HTMLElement.prototype` |
| command/commandfor | Chrome 135+ only | `'command' in HTMLButtonElement.prototype`（或 `'commandForElement'`） |
| base-select | Chrome 135 首发 | `CSS.supports('appearance', 'base-select')` |
| interestfor | 更新更窄 | `'interestForElement' in HTMLButtonElement.prototype` |

## 3. 对"按序操作 UI 控件核心流程"的落地启示

- **事件锚点取代固定等待**：每步操作后等 `toggle`（`newState==='open'`）或 dialog 的 `close`，而非 `waitForTimeout`——与 T37 VT 三 promise 同构的"声明式 API 就绪信号"模式。
- **定位钩子用声明关系**：`page.locator('button[commandfor="confirm-dialog"]')` 比 class/text 定位更稳，且天然绑定被测的声明契约（属性写错→测试即失败，正是要测的）。
- **多步菜单流剧本**：点击触发钮→断言 `:popover-open` + `aria-expanded=true`→点击选项→断言 popover 关闭（`toggle` newState=closed）+ `aria-expanded=false`→断言结果落地。light dismiss 路径单独成步：打开→点击外部→断言关闭。
- **dialog 确认流剧本**：点 `command="show-modal"`→断言 `dialog[open]` + `::backdrop` 存在→点背景处元素断言**不响应**（模态 inert 证据）→点 `value="delete"` 钮→断言 `close` 事件 `returnValue==='delete'`。Esc 关闭另立用例。
- **负向路径**：`beforetoggle` 可取消→注入 `preventDefault()` 监听器，断言点击后 popover 保持关闭，覆盖"禁止打开"业务分支。
- **自定义命令作探针**：`addInitScript` 挂全局 `command` 事件记录器（`window.__cmds.push(e.command)`），多控件按序操作后一次性断言命令序列，零截图定位步骤错序。
- **select 双层用例**：JS 层 `selectOption()` 走通主流程（跨浏览器稳）；UI 层点击打开 `::picker(select)` →点富内容 option→断言 `<selectedcontent>` 镜像 + `value`，仅 Chrome 跑，feature-detect 门控。
- **降级对断言**：同一页面在不支持浏览器断言优雅降级（popover 按钮点击无副作用/应用 fallback 生效），与 T37 skipTransition 双层用例同法。

## 4. token 效率要点

- 状态断言全走伪类/属性选择器（`:popover-open`、`[open]`）+ 事件 Promise，零截图；截图只留 `::backdrop` 视觉里程碑。
- feature-detect 矩阵在 `beforeAll` 一次 evaluate 聚合返回四个布尔，`test.skip` 按能力分流，避免逐用例探测往返。
- 命令序列/命令探针用一次性 `page.evaluate(() => window.__cmds)` 收尾断言，不在每步读。
- 研究侧 3 页分工：MDN=popover 事件/状态面、Chrome invoker=命令语义与 returnValue、Chrome select=base-select 结构与解析坑。

## 5. 可复用清单

- `waitToggle(el, 'open'|'closed')`：evaluate 挂一次性 `toggle` 监听过滤 `newState`，返回 Promise 供 await。
- `waitDialogClose(dialog)` → 返回 `returnValue` 的 Promise。
- 命令探针 addInitScript：`window.__cmds=[]; addEventListener('command', e=>__cmds.push(e.command))`。
- feature-detect 四件套 evaluate（见 §2.D 表）。
- popover 流程骨架：trigger 点击→`waitToggle open`→操作→`waitToggle closed`→aria 对断言。
- 工具：Playwright（`selectOption`、addInitScript、evaluate 事件桥）、`::picker(select)`/`:popover-open` 伪类选择器、`selectedcontent` 断言。
- 待跟进：`show-picker` 命令、details/media 内置命令（Open UI future-invokers）。

## 6. 参考来源

- https://developer.mozilla.org/en-US/docs/Web/API/Popover_API
- https://developer.chrome.com/blog/command-and-commandfor
- https://developer.chrome.com/blog/a-customizable-select
- https://open-ui.org/components/future-invokers.explainer/（内置命令路线图）
- https://developer.mozilla.org/docs/Learn_web_development/Extensions/Forms/Customizable_select（MDN select 专题）
