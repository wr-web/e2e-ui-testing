# T31 · e2e 测试混沌工程：故障注入 + 降级验证 + 流量回放

## 1. 一句话结论

把混沌工程搬进 e2e：用 **Toxiproxy（TCP 代理 + HTTP 控制面）在测试/CI 环境确定性注入延迟/断连/丢包**，用**稳态假设（UI 级可测输出）做断言**，再用 **GoReplay 录制生产流量镜像回放**补齐真实感——验证的是"系统在 turbulent 条件下仍保住核心流程"，而非只验证 happy path。

## 2. 核心方法

### 混沌实验四步（principlesofchaos）
1. 定义**稳态**：可测量的系统输出（吞吐、错误率、延迟分位数；e2e 层=核心流程能否走完）。
2. 假设对照组与实验组稳态都保持。
3. 注入**真实世界事件变量**：服务宕机、网络切断、硬盘故障、流量突增。
4. 比较两组稳态差异，试图证伪假设；扰不动稳态 = 信心。

### 高级原则（与测试设计直接相关）
- 围绕**系统行为输出**建假设，而非内部属性（"系统能工作"而非"怎么工作"）。
- 事件按潜在影响/预估频率排优先级；非故障事件（流量尖峰、扩缩容）也是变量。
- 强偏好生产流量实验；**自动化持续运行**；**最小爆炸半径**。

### Toxiproxy（Shopify，测试/CI 专用故障注入）
- 架构：Go TCP 代理（数据面）+ HTTP JSON 控制面（默认 **:8474**）；应用连接指向代理端口即可。
- **populate**：`POST /populate` 幂等批量建代理（name/listen/upstream/enabled），应用启动最早阶段调用；命名 `<app>_<env>_<store>_<shard>` 防冲突；可存 `config/toxiproxy.json` 由 `-config` 加载。
- **Toxics**（可挂 upstream/downstream 单向，`toxicity` 0~1 控制命中概率）：
  | toxic | 关键属性 | 模拟场景 |
  |---|---|---|
  | latency | latency±jitter ms | 慢网络/慢依赖 |
  | down | enabled=false（非 toxic） | 依赖整体宕机 |
  | bandwidth | rate KB/s | 弱网吞吐 |
  | timeout | timeout ms（0=挂起丢数据） | 无响应黑洞 |
  | reset_peer | timeout | Connection reset |
  | slow_close | delay ms | FIN 延迟 |
  | slicer | avg_size/variation/delay | TCP 分片粘连 |
  | limit_data | bytes | 传输中断流 |
  | packet_loss | loss_rate+correlation | 突发丢包（Wi-Fi/移动网） |
- `POST /reset`：一键启用全部代理并清空 toxics（**测试后清理兜底**）。
- 客户端：Ruby/Go/Python/Node/Java/Rust 等；无 toxic 时自身延迟 <100µs，不会成为瓶颈。

### GoReplay（生产流量镜像回放）
- **非代理**：daemon 监听网卡旁路抓包，不进关键路径，生产零改造零风险。
- 录制：`sudo ./gor --input-raw :8000 --output-file requests.gor`；回放：`--input-file requests.gor --output-http http://staging`；实时影子：`--input-raw :8000 --output-http http://staging`。
- 中间件可改写请求（换 host/token/脱敏）；input/output 还支持 Kafka/S3/stdout。

## 3. 对"按序操作 UI 控件核心流程"的落地启示

- **故障注入时机锚定步骤**：在多控件流程的关键步骤（如"提交订单"点击）**之前**注入 toxic，断言：loading 态出现、按钮防重复点击、超时后错误横幅、重试后终态成功、**已填表单不丢失**。
- **稳态 = 流程完成度**：混沌四步映射为 e2e 结构——对照组跑标准流程，实验组同流程+注入，断言两组终态一致（或实验组落在声明的降级态）。
- **分层选型**：
  - HTTP API 级故障 → Playwright `page.route`/MSW（最快，T17 已覆盖）；
  - TCP/DB/连接级故障 → Toxiproxy（真实连接行为：半开连接、reset、慢关闭，route 模拟不了）；
  - 流量真实感 → GoReplay 回放到 staging，再对 staging 跑核心 e2e 巡检测。
- **断路器/降级断言清单**：依赖 down 后——fallback UI 渲染、无级联白屏、错误率门禁内、恢复（`/reset`）后自动闭合回正常态。
- **确定性分级**：回归门禁用 `toxicity=1.0` 确定性故障；随机 `toxicity<1`/jitter 只进夜间浸泡套件，避免 CI flaky。
- **清理纪律**：每个混沌用例 `finally{ POST /reset }`，防故障泄漏到后续用例（同 worker 内污染）。

## 4. token 效率要点

- 取 README 中**两张表**（toxics 属性、HTTP endpoints）即覆盖 90% 使用面，不读源码。
- raw.githubusercontent 本环境 transport error 时，直接抓 `github.com/<org>/<repo>` 页面（README 内嵌），一次成功。
- 原则站只抽"四步+五原则"骨架，约 20 行笔记，不搬案例。

## 5. 可复用清单

- 起服：`docker run --rm -d --net=host ghcr.io/shopify/toxiproxy`（CLI：`--entrypoint=/toxiproxy-cli`）。
- CLI 链路：`toxiproxy-cli create -l localhost:26379 -u localhost:6379 redis` → `toxic add -t latency -a latency=1000 redis` → `toxic remove -n latency_downstream redis`。
- Playwright fixture 骨架：
  ```ts
  // 控制面直连 :8474，无需 node client
  const api = 'http://localhost:8474';
  await fetch(`${api}/populate`, {method:'POST', body: JSON.stringify(proxies)});
  await fetch(`${api}/proxies/api/toxics`, {method:'POST', body: JSON.stringify({
    name:'lat', type:'latency', stream:'downstream', toxicity:1,
    attributes:{latency:1500, jitter:200} })});
  // ... 跑按序 UI 流程 + 降级断言 ...
  finally { await fetch(`${api}/reset`, {method:'POST'}); }
  ```
- 混沌用例矩阵：{步骤 × toxic × 方向 × toxicity}，只覆盖高影响组合（提交/支付/保存 × latency/down/timeout/packet_loss）。
- GoReplay 两行：`--input-raw :8000 --output-file`（录）/ `--input-file --output-http staging`（放）。

## 6. 参考来源

- https://github.com/Shopify/toxiproxy （README 全量：toxics/HTTP API/populate/命名规范）
- https://github.com/buger/goreplay （现 probelabs/goreplay；影子流量与回放）
- https://principlesofchaos.org/ （混沌工程原则：四步实验法 + 五条高级原则）
