# T10 · 开源 agent 的 UI 操作链路（观察-决策-动作）解析

## 1. 一句话结论

主流 UI agent（browser-use 为典型）把每一步固化为 **Observe → Decide → Act → Post** 四段式闭环：序列化 DOM+截图观察、结构化输出内嵌"上一步评价"做断言、一次决策输出**有序动作批**顺序执行、后置失败计数与循环检测——这套协议可直接移植为核心流程测试的"每步断言 + 失败定位 + token 控制"骨架。

## 2. 核心方法（要点式）

### browser-use `Agent.step()`（agent/service.py，v0.13.x）

- **Phase 0 前置守卫**：captcha 求解等待，结果注入 `last_result` 供 LLM 感知。
- **Phase 1 Observe · `_prepare_context`**：
  - `browser_session.get_browser_state_summary(include_screenshot=True)` → 可交互元素序列化清单 + 截图；
  - `_update_action_models_for_page(url)`：**按页面过滤可用动作**；
  - MessageManager 组装 state 消息；`maybe_compact_messages` 压缩历史；
  - 注入 budget 警告 / replan 提示 / **loop-detection 提示**（停滞nudge）。
- **Phase 2 Decide · `_get_next_action`**：
  - `asyncio.wait_for(llm, llm_timeout)`（按模型 30–90s）+ 重试 + fallback_llm；
  - 结构化输出 `AgentOutput{ current_state:{thinking, evaluation_previous_goal, memory, next_goal}, action[] }`——**evaluation_previous_goal 即内建逐步断言**。
- **Act · `multi_act`**：`max_actions_per_step=5`，一个决策帧内**多动作按序执行**（点击→输入→选择连续批）。
- **Phase 3 Post · `_post_process`**：下载追踪、plan 更新、动作录入 loop detector；`consecutive_failures` 只计单动作步；检测 done。
- **错误兜底 `_handle_step_error`**：CDP 断连等待重连、浏览器关闭即终止；`step_timeout=180s`。
- **验收外包**：`use_judge` + `ground_truth` 由独立 judge LLM 判定任务完成度，主循环不自评。
- **速度档**：`flash_mode` 裁剪 plan/thinking 字段；Claude Sonnet 自动截图 1400×850；支持坐标点击的模型开启 coordinate clicking。

### OpenClaw（消费方 / 分层范式）

- Gateway 控制面统一管理 sessions/channels/tools；**browser 是一等工具**，非 main 会话沙箱默认 deny browser（权限分层）。
- 不自建浏览器链路，而是把 browser-use 作为 CLI/skill 接入：**通用对话 agent（决策意图）↔ 专用浏览器执行层（观察-动作原语）**。

### 共性协议

观察（状态序列化±视觉）→ 决策（结构化输出：评价+记忆+目标+动作）→ 动作（有序批执行）→ 后置（失败预算/停滞检测/强制收尾）。OpenHands 等编码 agent 的 UI 链路亦同构。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

1. **四段式测试步骨架**：每步 = 观察快照 → 决策（含对上一步的显式评价）→ 有序动作批 → 后置失败计数，天然覆盖"多控件按序操作 + 每步断言 + 失败定位"。
2. **断言内嵌决策协议**：把 `evaluation_previous_goal` 写进结构化输出 schema，断言成为协议必填字段，而非事后补丁；失败时 eval 字段直接给出定位文本。
3. **动作批 = 确定性子序列打包**：表单连续填写等可预测片段一次决策输出多动作顺序执行；LLM 只出现在真正决策点，与 T02 任务流分层（原子→任务→场景）吻合。
4. **混合回放策略**：主干用录制好的动作序列（`initial_actions` 式确定性回放），LLM 仅在断言失败/需自愈时介入——核心流程回归的成本最优解。
5. **agent 版 flaky 治理**：loop detection（停滞 nudge）+ consecutive_failures 上限 + 强制 done，对应 T07 的失败预算与隔离思想。
6. **验收分离**：终态断言交给独立 judge（LLM 或规则），执行循环不带偏；ground_truth 即用例的期望终态。
7. **权限/分层**：测试框架同样分层——用例层表达业务意图，执行层暴露观察-动作原语（browser-use 模式），互不泄漏细节。

## 4. token 效率要点

- 一帧结构化输出同时完成"评价+记忆+目标+动作"，避免多轮自由文本往返。
- `max_clickable_elements_length`（默认 40000 字符）截断元素清单；**按页面过滤动作**缩减 schema。
- `message_compaction` + `max_history_items` 压缩历史；`flash_mode` 裁字段换速度。
- 按模型差异化 `llm_timeout` 与截图尺寸（vision 按需，`use_vision='auto'`）。
- 动作批减少 LLM 调用次数：N 个控件操作 ≈ 1 次决策。

## 5. 可复用清单

- **协议骨架（伪码）**：
  ```
  loop until done:
    state = observe()              # DOM序列化+截图, 元素/动作按页过滤
    out  = llm_structured(state)   # {eval_prev, memory, next_goal, actions[≤k]}
    assert out.eval_prev           # 逐步断言+定位
    for a in out.actions: run(a)   # 有序动作批
    post()                         # 失败计数/停滞检测/超时兜底
  judge(ground_truth)              # 终态独立验收
  ```
- **模式**：AgentOutput 结构化协议；动作批；page-filtered actions；loop detector；judge+ground_truth；fallback_llm。
- **工具**：browser-use（Python lib / CLI，可嵌自定义 Tools）；OpenClaw browser tool（分层接入参考）。

## 6. 参考来源

- https://github.com/browser-use/browser-use （README/架构/集成模式）
- https://raw.githubusercontent.com/browser-use/browser-use/main/browser_use/agent/service.py （step/multi_act/AgentOutput 源码）
- https://github.com/openclaw/openclaw （Gateway+ browser 工具分层）
