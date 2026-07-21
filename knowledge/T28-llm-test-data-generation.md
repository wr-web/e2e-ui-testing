# T28 · LLM 驱动的测试数据自动生成

## 一句话结论

合成测试数据的可靠方法 = 三种生成模式（persona / taxonomy-stratified / evolution）并行产出 10× 候选 + 四级过滤器（embedding 去重→跨家族 LLM 评审→mode-collapse 门→人工抽检）留约 10% + 对真实分布校准后才可入 CI 门禁。

## 核心方法（要点式）

- **生成三模式并行**，单独使用会在其余两轴塌缩：
  1. persona-prompted：人设（年龄/职业/风格/情绪/方言）驱动措辞与意图多样性；人设必须来自真实用户研究，先抽样 50 条/人设剔除"漫画化"人设；
  2. taxonomy-stratified：把输入空间切成多维网格（intent×complexity×sentiment×dialect），按格配额生成，覆盖可审计（空格子=覆盖缺口可见）；格子由真实流量构建，无现实对应的格子丢弃不填；
  3. evolution：四算子加深——deepen（多跳推理）/ broaden（邻近意图）/ obscure（双义歧义）/ adversarial（越狱走私）；产出需对照 OWASP LLM Top10 与事故日志，剔除"幻觉边缘案例"。
- **四级过滤器**（每层都承重，总拒绝率 70~90% 属正常）：
  1. embedding 去重：cosine ≥0.92 拒掉，可拒 15~25%（字符串去重漏掉同义改写）；
  2. 跨家族敌对评审：生成者与评审者必须不同模型家族（Claude 生成→GPT/Gemini 判），同家族人机一致率低 15~25 分；拒 implausible / 风格塌缩 / label leakage / 答案可直接从输入推出；
  3. mode-collapse 门：对比真实参考分布——pairwise embedding 距离、unigram/bigram entropy（塌缩集低 15~30%）、HDBSCAN 簇数（塌缩集少 30~50%），任一明显偏低即重新生成；
  4. 人工抽检 5%，plausibility <0.85 整批拒。
- **对真实分布校准**（决定幸存者集能否进 CI）：centroid 距离 >0.15 cosine 即重生成；LLM 标注抽样 5% 人工重标，kappa <0.6 不可信；held-out utility——仅用合成集训练小分类器，在真实 held-out 上性能显著更低说明"生成器幻觉了一个世界"。
- **三类用途三档过滤强度**：eval 集最严（200~500 条/路由、阈值 0.8、抽检 10%、按簇报告分数——总分 78% 掩盖高风险簇 42% 必须当天红）；fine-tune 中档（5K~50K、阈值 0.7）；red-team 反转（拒"不像真实攻击"而非"太难"）。
- **schema-aware 工程实现**（DDG 检索印证）：解析 SQL DDL→识别 PK/FK→混合生成（Faker 定格式字段 + LLM 填语义字段）→约束校验→导出 SQL/CSV；本地小模型可用于结构化生成，但裸 LLM 输出常违反 schema/产出畸形 JSON，必须后置校验。
- **闭环**：生产 trace 上的失败 span 分数回流到下一轮生成目标，流水线是 recurring（夜间/周/漂移触发），非一次性。

## 对"按序操作 UI 控件的核心流程测试"的落地启示

- **流程参数矩阵 = taxonomy-stratified**：把核心流程的每个输入控件（金额/账号/日期/下拉项）作为一维，值域分档（正常/边界/非法/超长/Unicode/空），笛卡尔积按格配额生成用例数据，覆盖缺口在评审时一目了然，替代"拍脑袋造几条数据"。
- **persona 驱动操作风格**：同一注册/下单流程，按 persona 改变输入顺序、中途返回、输入法混入、慢速输入（防抖场景），把"按序操作"扩展为"多风格按序操作"矩阵。
- **evolution 造流程边缘案例**：对已有黄金路径用例跑四算子——deepen（加一步必填级联）、obscure（合法但双义的日期格式）、adversarial（注入式输入），让多控件流程覆盖真实流量稀少的硬场景。
- **PII-safe**：合成数据天然规避生产数据出域；生成时显式禁止真实邮箱/手机号段，配合 SecretsScanner 类确定性扫描兜底。
- **参照完整性**：DB 种子数据用 schema-aware 管线（DDL 解析→PK/FK 拓扑排序→按序插入），UI 测试需要的"已存在用户+历史订单"等前置态由同一管线保证，契合 T14 的 fixture 数据契约。
- **数据质量门禁**：合成批次进 fixture 库前过 dedupe+评审+judge，避免"垃圾数据→误报 UI bug"。

## token 效率要点

- 生成 10× 再过滤看似浪费，但评审可用廉价小模型做一级粗筛、跨家族大模型只判幸存者，成本大头在生成侧（可用本地模型承担结构化字段）。
- 结构化字段（email/电话/日期）交给 Faker 类确定性库，LLM 只生成语义字段——token 花在刀刃上且减少校验失败重试。
- 评审 rubric 用 Jinja2 模板复用，换 judge 模型不改 rubric；扫描器（正则/注入/密钥）为确定性零 token 前置过滤。
- 记录每格配额与拒绝原因，避免重复生成同一塌缩模式浪费 token。

## 可复用清单

- 工具：Faker/Mimesis（格式字段）；ai-evaluation SDK `CustomLLMJudge` + LiteLLMProvider（跨家族评审）；HDBSCAN + e5/text-embedding-3-large（塌缩检测）；Schema-Aware-Test-Data-Generator / specmint（DDL→混合生成参考实现）；Evidently synthetic data generator（LLM 评测集）。
- 模式：3 生成模式 × 4 级过滤 × 3 档强度；taxonomy 格子配额；judge 与 generator 异家族轮换；失败簇回流生成目标。
- 代码骨架（评审）：
  ```python
  judge = CustomLLMJudge(provider=LiteLLMProvider(), config={
    "model": "gpt-5",  # 与生成器不同家族
    "grading_criteria": "拒: (a)不像是真实用户会问 (b)风格塌缩 (c)label leakage (d)答案可由输入直接推出; 1.0留/0.0拒"})
  ```
- CI 门禁骨架：survivor 集按簇报告分数 + centroid 距离 + kappa 三项同时过线才合入 fixture 库。

## 参考来源

- https://futureagi.com/blog/definitive-guide-synthetic-data-generation-2026/ （三模式+四级过滤+校准方法论）
- https://github.com/Shruthie-2804/Schema-Aware-Test-Data-Generator （DDL 解析+PK/FK+Faker/LLM 混合）
- https://github.com/copyleftdev/specmint （本地 LLM+schema 合规生成）
- https://dl.acm.org/doi/10.1145/3814574.3816747 （结构化合成生成可靠性实证：裸 LLM 输出常违 schema）
- 关联已学：T14 数据隔离/fixture 契约、T34 AI 原生功能断言（语义相似度可用于 dedupe/校准）
