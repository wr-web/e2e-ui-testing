# T08 · 用例自动生成：录制回放（codegen/HAR）与 AI 从需求生成 e2e 脚本

## 1. 一句话结论

用例自动生成走"双轨"：人驱动用 **codegen** 录骨架 + **HAR** 固化网络层，AI 驱动用 **Playwright MCP**（可访问性快照而非截图）让 LLM 边探索边产出 spec 文件；两者产物都必须重构进任务分层（见 T02）并补断言后才算"完整测试"。

## 2. 核心方法

### 轨 A：人驱动录制（Playwright codegen）

- 启动：`npx playwright codegen <url>`；VS Code 里 `Record new` / `Record at cursor`（在已有用例光标处续录，适合增量补步骤）。
- 录制内容：click/fill 等动作 + 工具栏三类断言（visibility / text / value）——**录制期就生成断言**，避免事后补。
- 定位器：自动生成并优先 role > text > test-id；多匹配时自动细化保证唯一（与 T05 的优先级梯度一致）。
- 环境仿真旗标：`--viewport-size`、`--device`、`--color-scheme`、`--timezone/--geolocation/--lang`。
- 认证态复用：`--save-storage=auth.json` 录一次登录；之后 `--load-storage=auth.json` 从已登录态续录（auth.json 入 .gitignore）。
- 自定义前置：脚本里 `page.pause()` 可在任意 context 配置（如 route 拦截）下唤起录制器。

### 轨 B：网络层录制回放（HAR）

- 录制：`page.routeFromHAR(file, { url: glob, update: true })`，或 `browser.newContext({ recordHar })`，或 CLI `npx playwright open --save-har=x.har --save-har-glob="**/api/**"`。
- 回放：`update: false`（或去掉），请求由 HAR 满足、不打真实 API。
- 匹配规则：URL+HTTP 方法严格匹配；POST 还严格匹配 payload；多条命中时取 header 匹配最多者；重定向自动跟随。
- 治理：HAR 与 payload（.zip 或散文件）**提交进仓库**；可直接编辑 JSON 制造边界数据；定期 `update: true` 刷新防漂移。

### 轨 C：AI 驱动生成（Playwright MCP）

- LLM 通过 MCP 工具操作真实浏览器：观察 = `browser_snapshot`（可访问性树，**不用截图**），动作 = `browser_click/type/fill_form/select_option...`，元素用快照中的 `ref` 精确定位，天然确定性。
- token 友好设计：`browser_find`（按 text/regex 搜快照、只返回命中节点上下文，免去整树）；`browser_snapshot` 支持 `depth` 限深、`target` 取子树、`filename` 落盘；`--mobile` 用更轻的移动页面。
- 会话/环境：`--isolated` 内存 profile；`--storage-state` 注入登录态；`--init-page/--init-script` 预置页面状态；`secrets` 配置自动脱敏回显。
- 生态判断：官方指出对 coding agent，**CLI+SKILL 形态比 MCP 更省 token**（免大 schema 与整树入上下文）；MCP 适合需要持久浏览器态的探索式/自愈回路。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

1. **生成≠完成**：录制/生成产物是"动作流水"，需按 T02 三层结构重构（原子控件操作→业务任务→场景），把录制断言升级为业务里程碑断言。
2. 推荐流水线：需求文档 → AI(MCP) 探索应用生成草稿 spec → codegen 人工补录难走分支 → `routeFromHAR` 固化依赖 API → 入 CI 回放，全程确定性。
3. 多控件按序用例用 `Record at cursor` 逐步追加，每加一段立即跑一次，比一次性长录更易定位失败点。
4. HAR 回放把"按序操作"中的后端不确定性与 UI 逻辑解耦：核心流测 UI 编排，API 变化单独刷新 HAR。
5. 认证态用 storage-state 一次录制全局复用，核心流用例都从已登录态起步，去掉重复登录步骤。

## 4. token 效率要点

- AI 生成走可访问性快照，不走截图/VLM（官方明确"better than screenshot"）。
- 定位元素先用 `browser_find` 搜，再对命中子树 `browser_snapshot(target)`，避免整树入上下文。
- 快照/网络日志用 `filename` 落盘而非回传；`--snapshot-mode=none` 在纯动作步骤可进一步省。
- coding agent 场景优先 CLI+SKILL 而非常驻 MCP；录制期 token 只花一次，产出的 spec 之后运行零 LLM 成本。

## 5. 可复用清单

- 命令：`npx playwright codegen [--save-storage|--load-storage|--device|--viewport-size] <url>`
- 骨架：
  ```ts
  // 录制期：update:true 落 HAR；CI：update:false 回放
  await page.routeFromHAR('./hars/core.har', { url: '**/api/**', update: false });
  ```
- MCP 工具最小集：`browser_navigate → browser_snapshot/find → browser_click/type/fill_form → browser_wait_for`
- VS Code：`Record new` / `Record at cursor` / `Pick locator`。
- 认证复用：storageState 文件 + `.gitignore` 排除。

## 6. 参考来源

- https://playwright.dev/docs/codegen （Test generator 官方文档）
- https://playwright.dev/docs/mock （Mock APIs / HAR 录制回放）
- https://github.com/microsoft/playwright-mcp （README：快照驱动工具集、CLI vs MCP token 权衡）
