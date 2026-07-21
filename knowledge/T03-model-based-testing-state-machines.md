# T03 · 模型驱动测试（MBT）：状态机生成 UI 操作序列（GraphWalker/AltWalker）

## 1. 一句话结论

把被测系统建模为"顶点=断言、边=动作"的有向图，由生成器+停止条件自动产出操作序列——MBT 用一份模型同时获得核心路径覆盖、DRY 的前置步骤编排和可与干系人共享的覆盖视图；代价是建模与执行器接入成本，最适合状态丰富、路径组合爆炸的核心流程（认证、购物车、表单向导）。

## 2. 核心方法（要点式）

### GraphWalker 模型语义
- **edge = 动作/转移**：点击、输入、提交、API 调用、超时——把 SUT 推向新状态；**边内不做任何校验**。
- **vertex = 校验/断言**：只在这里断言"转移后确实落在预期状态"（页面可见、返回值正确、事件触发）。
- **model = 图**：start 元素 + generator（怎么走路径）+ stop condition（何时停）。
- EFSM 扩展：边可挂 **action**（更新模型变量，如 `logged_in=true`）与 **guard**（条件不满足则该边禁走，如"必须先建账号才能登录"）→ 用变量表达业务上下文，图保持精简。

### 生成器（路径策略）
- `random`：随机游走（drunkard's walk），模拟多样用户行为、擅长撞 bug。
- `weighted_random`：按边上的 weight 概率选边 → 让高频/高风险核心路径多走。
- `quick_random`：随机挑未访问边 + Dijkstra 最短路径走过去，大模型下快速铺盖（缺点：可能选中被 guard 挡住的路径）。
- `a_star`：到指定顶点/边的最短路径 → 生成"到达某核心状态"的最短用例。
- `predefined_path`：固定边序列 → 等价于确定性用例回放。

### 停止条件（可 AND/OR 组合、生成器可级联）
- `edge_coverage(n)` / `vertex_coverage(n)` / `requirement_coverage(n)`：覆盖百分比（重复走只计 1 次）。
- `reached_vertex(v)` / `reached_edge(e)` / `length(n)` / `time_duration(s)` / `never`。
- 组合例：`random(reached_vertex(v_X) && edge_coverage(100))`、`random(edge_coverage(100) || time_duration(500))`。

### 执行模式与工具链
- offline：先生成完整路径再执行（确定性、可入 CI）；online：REST/WebSocket 服务逐步 getNext/hasNext 驱动执行器。
- 工程闭环：`check`（模型静态检查）→ `init`/`generate`（生成测试代码骨架，每边每点一个方法）→ `verify`（代码对模型校验）→ `online/offline/walk`（执行）。
- AltWalker = GraphWalker 的 Python 执行器封装；GraphWalker 本体为 Java（Maven/CLI/Studio 可视化建模，正重写为 Rust 版 graphwalker-rs）。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **职责切分天然契合三层编排**：边方法=任务层（多控件按序点击/输入），顶点方法=步骤断言，模型本身=场景编排器；与 T02 的"原子→任务→场景"可叠加——边方法内部直接调用已有任务函数/页对象方法。
- **DRY 前置链**：改密、登出等深状态用例不再各自手写 login 前置；生成器自动把"从起点到目标状态"的按序操作串走出来，一处建模处处复用。
- **断言纪律**：断言只放顶点、动作只放边——强制"导航与校验分离"，失败即定位到具体顶点（业务状态），报告可读性高。
- **覆盖即需求追溯**：核心功能路径 = 边/顶点/需求标签覆盖，`edge_coverage(100)` 直接回答"核心路径测全没有"；权重把随机性偏向主流程。
- **CI 策略分两层**（GraphWalker 作者 Kristian 的实践建议）：
  - 关键冒烟/回归：固定路径——`predefined_path`、`a_star` 最短路径、或 seeded random / offline 生成，保证时长可控、失败可复现比对。
  - 探索性巡逻：seeded 或纯 `random(edge_coverage(100))` 长跑，专职撞新 bug。
- **建模切入点**：从"页面即状态、导航即边"起步成本最低（认证流标准建模范式）；变量+guard 处理登录态/账号态等上下文分支，避免为每个前置状态重复建页。
- 配套要求：稳定且唯一的定位器（向开发要 id/test-id，拒绝通用 XPath）、边/顶点日志体系（随机路径下靠日志还原走过什么）。

## 4. token 效率要点

- 模型（图 JSON/可视化）是**单份紧凑事实源**：N 条用例由生成器展开，维护/喂给 AI 的 token 只随图规模增长，不随用例数增长。
- 让 AI 生成/修改测试时只需给"图 + 边/顶点方法签名"，不需逐条用例上下文；新增覆盖 = 加边，token 增量 O(1)。
- 断言与动作分离 + 顶点命名即业务状态，失败日志自解释，省去让模型翻译堆栈的二次消耗。
- 随机巡逻发现 bug 后，用 `a_star(reached_vertex)` 抽最短复现路径固化为确定性用例——调试上下文最小。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 工具：GraphWalker（Java，CLI/Studio/Maven，graphwalker-rs 重写中）、AltWalker（Python 执行器 + Model Editor）、yEd（画 graphml）。
- 模式：顶点断言/边动作分离；action+guard 表达上下文；权重偏向核心路径；CI 双层（确定性回归 + 随机巡逻）；seed 复现随机路径。
- 运行骨架：
  ```bash
  altwalker check -m models/auth.json                       # 模型静态检查
  altwalker init -l python -m models/auth.json tests        # 生成骨架
  altwalker online -m models/auth.json "random(edge_coverage(100))" tests   # 巡逻
  altwalker online -m models/auth.json "a_star(reached_vertex(v_OrderDone))" tests  # 最短核心路径
  ```
- 边/顶点方法骨架（Python/AltWalker 风格，内部复用 T02 任务层）：
  ```python
  def e_login(self):          # 边=动作序列
      self.login_page.fill_form(self.data["user"]); self.login_page.submit()
      self.data["logged_in"] = True          # action：更新模型变量
  def v_home(self):           # 顶点=断言
      assert self.home_page.avatar_visible()
  # guard（模型 JSON 内）：e_login 上加 "guard": "data['account_created']"
  ```

## 6. 参考来源

- GraphWalker 官网（模型语义/CLI/Studio）：https://graphwalker.github.io/
- GraphWalker wiki · Generators and stop conditions：https://github.com/GraphWalker/graphwalker-project/wiki/Generators-and-stop-conditions
- Altom · State Transition Testing – Automated Tests for Authentication Flows（含 CI 随机性讨论）：https://altom.com/state-transition-testing-automated-tests-for-authentication-flows/
