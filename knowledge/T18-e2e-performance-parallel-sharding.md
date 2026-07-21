# T18 · e2e 套件性能剖析与并行/分片进阶

## 一句话结论
e2e 提速的主路径是「隔离改造 → fullyParallel 测试级并行 → CI 多机 shard → blob 报告合并」，配合 maxFailures 快速止损与按历史时长均衡分片，核心流程测试可在不牺牲隔离性的前提下把墙钟时间压缩到接近「最慢单条用例」。

## 核心方法（要点式）

### 1. 并行模型（单机）
- Playwright 默认**文件级并行**：每个 worker 是独立 OS 进程、独立浏览器；同文件内测试**按声明顺序串行**跑在同一 worker。
- `fullyParallel: true`（config/project/describe 三级）：升级为**测试级并行**，每条测试独立调度，是均衡分片的前提。
- `test.describe.configure({ mode: 'serial' })`：声明依赖型用例组串行（前挂后跳、整组重试）——官方不推荐，应优先做隔离。
- worker 控制：`--workers N` / `workers: process.env.CI ? 2 : undefined`；失败后 worker 被销毁重启保证环境纯净。
- 资源止损：`maxFailures` / `--max-failures=10`，套件大面积坏时提前终止省 CI 资源。
- `workerIndex`（环境变量 `TEST_WORKER_INDEX` / `testInfo.workerIndex`）：worker 级 fixture 按索引建独立 DB 用户/命名空间，是并行安全的通用隔离键（呼应 T14）。

### 2. 分片（多机）
- `--shard=x/y`：把套件拆 y 份，CI matrix 并行跑，理论提速 y 倍。
- **粒度决定均衡**：
  - 有 `fullyParallel` → 按**测试条数**均匀分配（推荐）；
  - 无 → 按**文件**分配，文件大小不均会导致某 shard 成为长尾；此时需保持文件小而匀。
- 报告合并：CI 上用 `reporter: 'blob'`（含 trace/截图等全部附件，文件名带 shard 号不冲突）；各 shard 上传 artifact → 汇总 job 下载到单目录 → `npx playwright merge-reports --reporter html ./all-blob-reports` 输出统一 HTML 报告；跨 OS 合并需 `--config` 指定 testDir 消歧。
- 多环境（非分片）跑同一套件：用 `testConfig.tag` 打环境标签，blob/merge 自动区分。
- GitHub Actions 骨架：`strategy.matrix: { shardIndex: [1..4], shardTotal: [4] }` + `fail-fast: false`；merge job `needs: [playwright-tests]` 且 `if: ${{ !cancelled() }}`。

### 3. 瓶颈 profiling 与进阶均衡
- 先量后优：JSON reporter（`--reporter=json`）落盘每条用例 duration，找出 P95 长尾文件/用例；trace viewer 看单条内网络等待/渲染/actionability 等待占比。
- 常见耗时源：串行 `beforeAll` 重建数据（→ worker 级 fixture 复用）、sleep 式等待（→ web-first 断言，见 T07）、登录重复（→ storageState 复用，见 T01）、大文件内串行用例（→ fullyParallel 拆并发）。
- weight-based sharding：官方 shard 只按条数/文件均分；按时长权重需自建——读上轮 JSON 报告 duration，贪心装箱（LPT 算法）生成每 shard 的 `--grep` 或 test list 文件，每日回算权重；接入第三方编排（Currents、Sorry-Cypress）可免自建。
- shard 数经验值：`shardTotal ≈ 总时长 / 目标墙钟`，且 ≥ 最慢单条用例数可并行的下限；过多 shard 会被启动开销（install/browser download）反噬。

## 对「按序操作 UI 控件的核心流程测试」的落地启示
1. 多步骤流程用例内部天然串行（步骤即断言链），**提速靠用例间并行而非拆步骤**；不要为了并行把一条流程拆成多文件传递状态。
2. 流程类用例通常最重，是长尾元凶：优先把它们的 setup（登录/建数据）下沉为 storageState + worker fixture，把墙钟从「流程时长 ×N」压到「流程时长 ×1」。
3. 真正互相依赖的流程段用 `mode: 'serial'` 收敛在同一 worker，同时把**其余全部用例**开 fullyParallel——串行只应是例外标注。
4. 失败定位不受并行影响：blob 合并后单报告内按 tag/文件过滤，trace 直挂失败步。

## token 效率要点
- 官方两页文档即覆盖 90% 实践；合并报告 CLI 细节已在 sharding 页内，无需单独 fetch。
- 权重分片只需落盘 JSON 报告 + 一个装箱脚本，零额外依赖；先按条数 shard 观察不均衡度，再决定是否上权重，避免过度工程。

## 可复用清单
- `fullyParallel: true` + `workers: process.env.CI ? 2 : undefined` + `maxFailures: process.env.CI ? 10 : undefined` 的 config 三件套。
- CI 矩阵：`--shard=${{ matrix.shardIndex }}/${{ matrix.shardTotal }}` + blob artifact + merge job 骨架（见 sharding 文档完整 YAML）。
- worker 隔离 fixture：`user-${test.info().workerIndex}` worker-scope 建删用户模板。
- 权重装箱脚本：JSON 报告 → duration 表 → LPT 装箱 → `--grep`/test list 输出。

## 参考来源
- https://playwright.dev/docs/test-sharding（含 merge-reports、GH Actions 完整示例）
- https://playwright.dev/docs/test-parallel
