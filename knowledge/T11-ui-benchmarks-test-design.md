# T11 · WebArena / OSWorld / Mind2Web 对核心流程测试设计的借鉴

## 1. 一句话结论

三大基准的共同范式是 **"任务 = 初始状态配置 + 真实环境操作 + 执行式终态校验"**：用自托管真实应用与种子数据保证可复现，用"状态校验"替代"动作序列匹配"做判定（容忍多路径），用步级指标做失败定位——这正是"多控件按序操作"核心流程测试应采用的用例结构与断言哲学。

## 2. 核心方法（要点式）

### WebArena（arXiv:2307.13854）

- **问题**：agent 在简化合成环境评测，与真实场景脱节。
- **方法**：自托管 4 域全功能网站（电商/论坛/协作开发/CMS，docker 可复现）+ 工具（地图）+ 知识库（用户手册）；任务长链路、多样。
- **评估**：聚焦 **functional correctness of task completions**——校验任务完成后的功能状态，而非操作轨迹；任务分"信息检索型/操作型"。
- **结果**：最佳 GPT-4 agent 端到端成功率 14.41% vs 人类 78.24%。

### OSWorld（arXiv:2404.07972）

- **问题**：缺统一、交互式、跨应用的真实 OS 级评测环境。
- **方法**：369 个真实任务，跨 Ubuntu/Windows/macOS、web+桌面+文件 I/O+多应用工作流；每任务 = **initial state setup configuration（声明式初始状态）+ custom execution-based evaluation script（执行式评估脚本，读系统/文件/应用状态判定）**。
- **结果**：最佳模型 12.24% vs 人类 72.36%；失败主因 = **GUI grounding 失败 + 操作知识缺失**（论文归因分析）。

### Mind2Web（arXiv:2306.06070）

- **问题**：已有 web 数据集要么仿真网站、要么覆盖面窄。
- **方法**：2000+ 任务、137 个真实网站、31 域，众包**动作序列**（click/type/select 等交互模式全集）；三要素 = 域/站/任务多样性 + 真实网站 + 广谱交互模式。
- **方法（MindAct）**：原始 HTML 过大 → **小 LM 先过滤候选元素，大 LM 再决策**（两阶段 ranking），效果与效率双升。
- **评估**：离线步级指标（step success rate，操作+元素匹配）。

### 三者对比（测试视角）

| 基准 | 环境 | 判定方式 | 粒度 |
|------|------|----------|------|
| Mind2Web | 真实网站快照（离线） | 动作序列匹配 | 步级 |
| WebArena | 自托管真实应用 | 状态校验（含字符串匹配/URL/程序校验） | 终态 |
| OSWorld | 真实 OS VM | 执行式评估脚本（最通用） | 终态 |

→ 趋势：从"轨迹对不对"走向"状态对不对"；轨迹只用于定位，不用于判定。

## 3. 对"按序操作 UI 控件核心流程测试"的落地启示

1. **断言判状态，不判路径**：终态断言校验功能结果（DB/文件/页面关键状态），允许操作路径有弹性——UI 文案微调、合法替代路径不炸用例（与 T07 降 flaky 一致）。
2. **双层断言结构**：终态状态断言做"判定"，里程碑断言（每步关键状态）只做"定位"——对应 Mind2Web 步级 + WebArena/OSWorld 终态的组合；里程碑失败≠用例失败，只标记失败点。
3. **用例即配置四元组**：`{intent, setup_config, action_sequence, eval_script}`——setup（种子数据/登录态/环境快照）与 eval（状态校验脚本）声明化，与操作序列解耦（OSWorld 模式），提升可维护性与可复现性。
4. **自托管真实环境快照**：核心流程回归在固定版本的真实应用镜像 + 确定性种子数据上跑（WebArena 模式），环境即代码、版本锁定，杜绝"环境漂移导致假失败"。
5. **交互模式覆盖采样**：核心流程用例的控件操作组合（click/type/select/scroll 序列）参考 Mind2Web 的真实交互分布设计，而非拍脑袋。
6. **失败归因两分类**：借鉴 OSWorld 归因——把失败归为 grounding 类（元素找不到/点不中，→ T05 自愈）与 knowledge 类（不知道下一步做什么，→ T04 知识库/手册注入），分别治理。
7. **AI 不替代确定性脚本**：agent 端到端成功率 ~14%（WebArena）说明核心流程回归主干必须确定性回放，AI 只做生成、自愈与探索（与 T08/T10 结论互证）。

## 4. token 效率要点

- arXiv 摘要页即含"问题→方法→关键数字"，3 摘要 ≈ 3 页完成三论文提炼，不读全文。
- 状态断言用**脚本执行**（OSWorld execution-based eval），判定零 LLM token；LLM judge 留给无规则可写的主观验收（T10 judge 模式兜底）。
- Mind2Web 两阶段（小模型粗筛元素→大模型决策）复用于测试 AI 定位，与 T06 三重过滤同源。
- 环境/数据 fixture 复用减少"重新理解环境"的 token 开销。

## 5. 可复用清单

- **用例描述骨架**：
  ```
  case:
    intent: "完成下单主流程"          # 业务意图
    setup:  {snapshot: shop-v3.2, seed: fixtures/order-seed.sql, auth: user}
    steps:  [login, search, add_to_cart, checkout]   # 每步带里程碑断言(仅定位)
    eval:   |                         # 终态状态断言(判定依据)
      assert db.orders.count == 1
      assert page.url matches /order-confirm/
  ```
- **双层断言模板**：`milestone(step)`（软断言/定位）+ `verify_final_state()`（硬断言/判定）。
- **指标**：端到端成功率（回归口径）、步级成功率（定位口径）、grounding/knowledge 失败归因占比。
- **模式**：声明式 setup/eval 解耦；环境快照 + 种子数据；轨迹只用于 trace 报告不做判定。

## 6. 参考来源

- https://arxiv.org/abs/2307.13854 （WebArena，NeurIPS'23 D&B）
- https://arxiv.org/abs/2404.07972 （OSWorld，NeurIPS'24 D&B）
- https://arxiv.org/abs/2306.06070 （Mind2Web，NeurIPS'23 Spotlight）
