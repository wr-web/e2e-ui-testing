# T16 · 测试影响分析与智能选择（TIA / Predictive Test Selection）

## 1. 一句话结论

e2e 提速的第一性手段不是"跑得更快"而是"跑得更少"：用**确定性三层选择**（L0 内置旗标 → L1 依赖图 affected → L2 历史数据 ML 预测）把 PR 上的执行集压缩到变更相关子集，同时用"核心链路冒烟必跑 + 合并前/夜间全量"兜底漏选风险——Meta 实践证明可以 2× 降本且仍捕获 >99.9% 的坏变更。

## 2. 核心方法（要点式）

### 2.1 L0：Playwright 内置选择旗标（零基建）
- `--only-changed [ref]`：只跑 HEAD 与 ref 之间有变更的测试文件（默认跑未提交变更，仅支持 Git）；官方发布说明补充其会做 import 依赖分析，把"引用了变更文件的测试文件"一并纳入——本质是按 import 图反向定位受影响测试。
- `--last-failed`：只重跑上次失败的用例（读 `<outputDir>/.last-run.json`，可用 `--last-failed-file` 指定路径）→ 本地修复后验证、CI 重试阶段的天然"选择器"。
- `--test-list <file>` / `--test-list-invert <file>`：从文件读入要跑/要跳的测试清单（格式同 `--list` 输出，支持 `[project] › 文件 › suite › 用例` 全限定写法）→ **外部 TIA 系统的标准接入点**：选择逻辑放外面算，Playwright 只消费清单。
- 配套：`--pass-with-no-tests`（选空不报错）、`--shard`（选中子集再分片）、`-x/--max-failures`（快速失败）。

### 2.2 L1：依赖图 affected（Nx 模式，确定性、可解释）
- `nx affected -t test` 四步：git diff 得变更文件 → project graph 定位所属项目 → 沿依赖边找下游项目 → 只在该子集上跑任务。
- base/head 语义：本地默认 base=main、head=工作区；CI 必须显式 `--base=origin/main --head=$PR_BRANCH`（或 NX_BASE/NX_HEAD 环境变量）；**推荐 base=main 上最近一次 CI 成功的 commit**，保证覆盖上次绿灯以来的全部变更。
- 保守兜底规则（宁可多跑）：lockfile 变更默认全部项目 affected（`projectsAffectedByDependencyUpdates` 可配 all/auto/白名单）；`.gitignore`/`.nxignore` 命中文件不参与计算；非 git 环境用 `--files` 显式传入。
- 已知边界：改"热点公共库"≈全量；同一 affected 集会随每次 push 重复跑 → 需与 remote cache / 分布式执行（DTE）组合。

### 2.3 L2：ML 预测选择（Meta Predictive Test Selection，arXiv:1810.05286）
- 问题定义：monorepo + 高频提交下"跑全部潜在受影响测试"不可行 → 把选择建模为从历史结果学习的预测问题。
- 方法：基础 ML（非深度模型）从历史"变更×测试结果"数据集学习，对每个变更选出测试子集；模型显式建模**测试结果的不确定性（flakiness）**，不把历史失败当确定信号。
- 投产效果：测试基础设施成本降 2×；仍上报 >95% 的单个测试失败、>99.9% 的坏变更。
- 关键思想：选择目标是**概率保证**（漏报率上界）而非精确覆盖——接受可控漏选，用数学上界换数量级提速。

### 2.4 三层对比
| 层 | 依据 | 成本/基建 | 漏选风险 | 适用 |
|----|------|-----------|----------|------|
| L0 内置旗标 | git diff + import 图 | 零 | 中（只覆盖代码可达） | 任何 Playwright 项目即刻可用 |
| L1 affected | 项目依赖图 | 低（monorepo 工具自带） | 低（保守兜底规则） | Nx/Turborepo monorepo |
| L2 ML 预测 | 历史结果数据库 | 高（需数据采集管线） | 概率有界（需监控） | 大套件+高频 CI（>千级用例） |

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

1. **核心流程永不入选**：登录→下单→支付这类主链路冒烟打 `critical` tag，PR 上无条件全跑；TIA 只裁剪长尾功能回归集。选择系统的 SLA = "critical 集合零漏选"。
2. **建立"代码→e2e"映射**（选择的准确性来源）：
   - monorepo：让 e2e 项目在项目图中依赖被测 app/lib（Nx 自然生效）；
   - 非 monorepo：用 tag 约定（`-g @checkout`）把 spec 挂到功能域，变更路径→tag 的映射表放仓库内维护；
   - page object / fixture 改动视为该域全部用例受影响（等价 lockfile 保守规则）。
3. **选择结果落到 `--test-list`**：自研选择器（脚本/服务）输出 Playwright 清单格式 → CI 统一入口 `playwright test --test-list selected.txt --pass-with-no-tests --shard=x/y`，与分片、重试正交组合。
4. **历史数据即资产**：自定义 JSON reporter 落库 `{test_id, commit, result, duration, retry_count}`——既喂养 L2 预测，也直接支撑 T18 的 weight-based sharding 与 T07 flaky 治理，一次采集三处复用。
5. **兜底节奏**：PR=选择集，merge queue=全量，nightly=全量+全浏览器矩阵；监控"逃逸率"（全量发现但选择集未发现的失败）>阈值即回退到更保守策略。

## 4. token 效率要点

- 选择是最便宜的省 token 手段：**不跑 = 零 token/零耗时**；优先级排序 skip > cache > `--last-failed` > AI 失败归因。
- L0/L1 纯 git diff + 静态图计算，确定性、0 LLM token；任何"AI 帮忙选用例"的方案都应排在这两层之后。
- AI agent 参与测试时，只把**选中用例的清单与代码上下文**喂给模型，绝不给全量套件。
- 选择系统自身维护成本也要算 token/工时：L0 一小时接入，L1 一天，L2 按月计——按套件规模选最低够用的层。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 命令：
  - `npx playwright test --only-changed=origin/main`
  - `npx playwright test --last-failed`
  - `npx playwright test --test-list ci/selected.txt --pass-with-no-tests --shard=${SHARD}/${SHARDS}`
  - `nx affected -t e2e --base=$NX_BASE --head=$NX_HEAD`（NX_BASE=main 上次成功 commit）
- CI 骨架：PR(open/sync) → L0/L1 选择 → critical 冒烟 ∪ 选中集 → 分片并行 → merge queue 全量 → nightly 全矩阵。
- 产物契约：`.last-run.json`（失败集）、`selected.txt`（选择集）、`history.ndjson`（每用例行：id/commit/result/duration）。
- 保守触发全量的规则清单：lockfile、playwright.config、global-setup、共享 fixture/page object 基类、CI 工作流文件变更。
- 监控指标：选择集占比、PR 反馈时长 p50/p95、逃逸率、漏选归因 Top-N。

## 6. 参考来源

- Playwright CLI 文档（--only-changed / --last-failed / --test-list / --shard）：https://playwright.dev/docs/test-cli
- Machalica et al., "Predictive Test Selection"（Meta，ICSE-SEIP 2019）：https://arxiv.org/abs/1810.05286
- Nx Affected 文档：https://nx.dev/ci/features/affected
