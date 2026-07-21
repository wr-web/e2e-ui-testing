# T22 · e2e 安全测试集成：OWASP ZAP + Playwright + CI DAST

## 1. 一句话结论

把 Playwright e2e 流量经 ZAP 代理做被动扫描（零额外用例成本），认证态双用后按需主动扫描，用 ZAP Automation Framework 单 YAML 驱动并以 exitStatus 把风险等级变成 CI 门禁。

## 2. 核心方法（要点式）

- **流量复用（proxy chaining）**：Playwright context 配 `proxy: { server: 'http://127.0.0.1:8888' }` 指向 ZAP daemon；正常跑按序操作 e2e，ZAP passive scan 自动分析全部请求/响应（XSS 迹象、CSP 缺失、敏感数据泄露、cookie 无 HttpOnly/Secure 等）。安全覆盖"搭车"功能测试。
- **认证态双用**：Playwright `global-setup` 一次登录产出 `storageState.json`；同一 session 喂给 ZAP（context 配置或 HAR import），扫到登录后攻击面——spider 自己爬不进认证区。
- **被动 / 主动分层**：
  - 被动（每 PR 跑）：e2e 流量 → `passiveScan-wait` → 报告。快、无创、确定性高。
  - 主动（夜间/定时）：`spider` / `spiderAjax` → `activeScan`。有侵入性（真实提交表单、注入 payload），只打 staging。
- **多步有序流程**：ZAP AF 的 `sequence-import`（从 HAR 建序列）+ `sequence-activeScan` 保持步骤顺序扫描——直接对应"按序操作多控件"场景（如结账链路）。
- **Automation Framework（AF）**：单 YAML plan = `environment` + jobs（spider / spiderAjax / activeScan / passiveScan-config / passiveScan-wait / report / alertFilter / exitStatus / replacer / requestor…）。运行：`zap.sh -cmd -autorun zap.yaml`；退出码 0=干净 / 1=plan 错误 / 2=有警告。
- **plan 内断言**：AF 支持 Job Tests（如告警阈值、统计校验）；`exitStatus` job 按扫描结果设退出码 → CI 红绿门。
- **降噪**：`alertFilter` job 按规则抑制已知误报；门禁只 fail High（中低进报告不阻断），防告警洪水。
- **CI 形态**：`docker run -d -p 127.0.0.1:8888:8888 owasp/zap2docker-stable zap.sh -daemon -host 0.0.0.0 -port 8888 -config api.disablekey=true`（仅可信 CI 内）；跑完上传 HTML/JSON/MD 报告为 artifacts，按 High/Medium/Low/Info 分类，可回写 PR 评论。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- 按序多控件操作流（登录→表单→提交→断言）天然是 DAST 最佳流量发生器：深链路、多步表单是爬虫到不了的攻击面，代理复用让已有用例直接变现为安全覆盖，**不需要为安全再写一套流**。
- 每步断言的同时可免费得安全断言：被动扫描对每一步的响应做规则检查，失败定位沿用 e2e 的 step 边界（哪一步引入的告警）。
- `storageState` 模式（T01/T08 已沉淀）在这里第三次复用：功能测试、录制生成、安全扫描共享一份认证态。
- 与 T17 的边界：安全扫描必须打**真实 staging**（mock 会掩盖漏洞），mock 分层与安全扫描分层互斥，CI 里分开 job。
- 轻量补充：Playwright 端可直接对响应体跑密钥/PII 正则断言（route 拦截，见 T17），不等 ZAP 也能拦敏感数据泄露。

## 4. token 效率要点

- 被动模式复用存量 e2e 流量：新增安全覆盖的边际编排成本 ≈ 一个 proxy 配置 + 一个 YAML。
- AF 单 YAML 替代自写 ZAP API 编排脚本（zapclient 逐调用），配置即文档，review 成本低。
- alertFilter + 只 fail High：把误报 triage 从"每次 CI 人工看"降为"一次性规则维护"。
- 主动扫描放夜间独立 pipeline，不占 PR 反馈时长与算力。

## 5. 可复用清单

- **ZAP daemon（CI）**：`docker run -u zap -d -p 127.0.0.1:8888:8888 owasp/zap2docker-stable zap.sh -daemon -host 0.0.0.0 -port 8888 -config api.disablekey=true`
- **Playwright 接代理**：
  ```ts
  use: { proxy: { server: 'http://127.0.0.1:8888', bypass: 'localhost' },
         ignoreHTTPSErrors: true, storageState: 'storageState.json' }
  ```
- **zap.yaml 骨架**：
  ```yaml
  env: { contexts: [{ name: ctx, urls: ['https://staging.example.com'] }] }
  jobs:
    - type: passiveScan-wait        # 等被动队列清空
    - type: report                  # HTML/JSON/MD
    - type: alertFilter             # 误报抑制规则
    - type: exitStatus              # High→非零退出码
    # 夜间主动档追加: spider / spiderAjax / sequence-import(HAR) / activeScan
  ```
- **CI 步骤序列**：起 ZAP docker → 健康检查 8888 → global-setup 登录 → 跑 e2e（经代理）→ `passiveScan-wait` → 出报告 → 按 exitStatus 门禁 → 上传 artifacts。
- **坑**：自签证书需 `ignoreHTTPSErrors`；ZAP 会改/注入流量，功能断言若对响应体敏感需评估；`api.disablekey=true` 仅限隔离 CI 网络；主动扫描禁打生产。

## 6. 参考来源

- ZAP Automation Framework 官方文档：https://www.zaproxy.org/docs/automate/automation-framework/ （jobs 全集、退出码、Job Tests）
- playwright-zap-dast 参考实现 README：https://github.com/kston83/playwright-zap-dast （daemon 起法、storageState 双用、per-URL 报告、GH Actions 流程）
- 检索（DDG）确认生态实践：ZAP proxy 捕获 Playwright 流量 + spider/AJAX spider + CI 报告为该集成主流形态（7edge、Medium 多篇 2025-2026 一致）。
