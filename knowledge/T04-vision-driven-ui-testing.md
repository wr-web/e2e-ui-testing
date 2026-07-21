# T04 · AI 视觉驱动 UI 测试：VLM 控件定位与 screenshot grounding（SeeAct / UI-TARS / AppAgent）

## 1. 一句话结论

三篇论文共同指向：VLM 做 UI 操作的瓶颈不在"规划"而在 **grounding**（把动作落到具体控件）；工程落地应采用"文本结构（DOM/a11y）为主、视觉截图为辅"的混合 grounding，并把"探索/演示沉淀知识库 + 每步里程碑断言"引入测试链路——纯视觉坐标点击只作自愈兜底。

## 2. 核心方法（要点式）

### SeeAct（GPT-4V is a Generalist Web Agent, if Grounded, 2024）
- 问题定义：LMM 能否作为通用 web agent，按自然语言指令在任意真实网站完成任务；评测 = Mind2Web 离线缓存站 + 自研在线评测工具跑 live 网站。
- 关键发现：**规划与落地可分离**。若人工把 GPT-4V 的文本计划 ground 成真实动作（oracle grounding），live 网站任务成功率 51.1%，远超 GPT-4 文本版与专门微调的 FLAN-T5/BLIP-2 → 计划能力强，**grounding 是主瓶颈**。
- grounding 策略对比：纯 set-of-mark（SoM，截图上给元素画编号框）提示**效果不佳**；最佳策略是 **HTML 结构 + 视觉两者结合**（候选元素从 DOM 筛出，再结合截图确认）。

### UI-TARS（字节，2025）
- 原生 GUI agent 模型：**只输入截图**，直接输出类人键鼠动作，端到端单模型，不依赖 GPT-4o 包装 + 手工 prompt 工作流。
- 四项设计：① 增强感知——大规模 GUI 截图数据集做上下文感知理解与元素描述；② **统一动作建模**——跨平台（Web/桌面/移动）标准化动作空间，大规模动作轨迹训练出精准 grounding；③ **System-2 推理**——任务分解、反思（reflection）、**里程碑识别**（milestone recognition）等多步决策模式；④ 反思式在线轨迹迭代训练——自动采集/过滤/修正交互轨迹，从错误中持续学习。
- 成绩：OSWorld 24.6（50 步）超 Claude 22.0；AndroidWorld 46.6 超 GPT-4o 34.5；10+ GUI 基准 SOTA（感知/grounding/执行三维度）。

### AppAgent（2023，CHI 2025）
- 多模态 agent 像人一样操作手机 app：**简化动作空间**（tap/swipe/type 等），不依赖系统后端接口（XML/无障碍树也非必需）→ 通用性强。
- 核心创新是**学习方式**：agent 通过自主探索 app、或观察人类演示，自动生成一份**知识库（操作文档）**；执行复杂任务时检索该知识库指导操作。50 任务 × 10 个 app 验证可行。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **架构分层：plan 层 / ground 层分离**。测试 DSL 的每一步（"点击结算按钮"）是 plan；定位器解析是 ground。AI 参与时也让 LLM 只输出"做什么"，由独立 grounding 模块（role/text/test-id → 视觉兜底）解析"点哪里"——与 T02 三层编排天然对齐。
- **混合 grounding 优于纯视觉**：SeeAct 实证 HTML+视觉 > 纯 SoM。落地顺序：a11y/DOM 多策略定位（主）→ 截图 SoM 让 VLM 选编号（辅）→ 裸坐标点击（仅自愈兜底，脆弱：分辨率/布局漂移即失效）。
- **里程碑识别 = 步骤断言**：UI-TARS 的 milestone recognition 正是"每完成一个子目标验证一次"，对应核心流程中每个任务步骤后的断言点（呼应 T03 顶点断言）；reflection 对应失败时的重试/自愈分支。
- **探索/演示 → 知识库**：AppAgent 模式可直接映射为"录制回放 + 探索爬取自动沉淀页面对象/操作手册"，后续用例与 AI 生成复用该库，避免每次重新理解页面。
- **统一动作空间**：click / type / select / scroll / assert 抽象成跨 Web/移动/桌面的最小动作集（UI-TARS 验证可行），为 T13 跨端统一抽象铺路。
- **AI 断言补充视觉语义**：对"图表渲染正确""视频在播放"等 DOM 断言无力的场景，用 VLM 截图问答做断言，是高信号补充而非主力。

## 4. token 效率要点

- 截图 token 单价远高于文本：**优先喂压缩后的 a11y tree / 候选元素列表**（SeeAct 从 DOM 预筛候选再给模型选，而非全量 HTML），截图仅在文本 grounding 失败时追加。
- SoM 让模型**输出元素编号而非坐标描述**，显著压缩输出 token；但须配合 DOM 候选才可靠（SeeAct 结论）。
- AppAgent 知识库 = **一次探索沉淀、长期复用**：后续任务只检索相关小文档，不重复喂全页面上下文。
- 私有部署 UI-TARS 类开源小模型做 grounding，比每步调 GPT-4o 包装框架成本低一个数量级，且动作空间固定、输出可预测。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 项目：SeeAct（github.com/OSU-NLP-Group/SeeAct，含在线评测工具）、UI-TARS（github.com/bytedance/UI-TARS，开源模型+桌面端）、AppAgent（github.com/mnotgod96/AppAgent）。
- 模式：plan/ground 分层；DOM 候选预筛 + 视觉确认；SoM 编号选择；探索/演示→知识库；统一动作空间；milestone=步骤断言、reflection=自愈重试。
- 混合 grounding fallback 骨架：
  ```python
  def ai_ground(step: str, page) -> Locator:
      # 1) 文本结构主路：压缩 a11y tree 候选，LLM 选元素 ref
      if loc := pick_from_a11y(step, page.accessibility.snapshot()):
          return loc
      # 2) 视觉辅路：截图 + SoM 编号，VLM 选编号 → 映射回元素
      if el := pick_from_som_screenshot(step, som_shot(page)):
          return el
      # 3) 兜底：VLM 直接给坐标（记录告警，纳入 flaky 监控）
      return page.mouse.at(vlm_xy(step, page.screenshot()))
  ```
- 断言骨架：DOM 断言为主；`vlm_assert(shot, "结算页应显示订单总额")` 仅用于视觉语义场景。

## 6. 参考来源

- SeeAct 论文（arXiv:2401.01614）：https://arxiv.org/abs/2401.01614
- UI-TARS 论文（arXiv:2501.12326）：https://arxiv.org/abs/2501.12326
- AppAgent 论文（arXiv:2312.13771）：https://arxiv.org/abs/2312.13771
