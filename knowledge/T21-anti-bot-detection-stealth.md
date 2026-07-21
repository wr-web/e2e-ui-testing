# T21 · 反自动化检测对抗：stealth 策略与 CDP 泄漏修复

## 1. 一句话结论

对抗 Bot 检测分四层（JS 指纹 / CDP 信号 / 网络指纹 / 行为），现代前沿已从"JS 注入改写 navigator"（stealth 插件）演进到"修库源码堵 CDP 泄漏"（rebrowser-patches）；但对自家产品的 e2e，首选永远是让基础设施开测试旁路，stealth 只是无法改环境时的兜底。

## 2. 核心方法（要点式）

**检测四层级（防御方视角即对抗清单）**
- L1 JS 指纹：`navigator.webdriver`、UA 中 `HeadlessChrome`、缺失 plugins/mimetypes、webgl.vendor=Google、iframe.contentWindow、chrome.runtime、Accept-Language 头大小写。
- L2 CDP 信号：`Runtime.Enable` 命令本身可被页面 JS 探测（Cloudflare/DataDome 均在用）——这是 stealth 插件**无法**修的，因为问题在库与浏览器的协议层。
- L3 网络指纹：IP 信誉（机房 IP 直接挂）、TLS/HTTP2 指纹、header 顺序。
- L4 行为：鼠标轨迹、时序、reCAPTCHA v3 行为分。

**三代对抗工具演进**
1. undetected-chromedriver（Selenium）：patch chromedriver 二进制；v3.4 思路反转——不再删改注入变量，而是"阻止变量被注入"。明确不隐藏 IP，机房出口无效。
2. puppeteer-extra-plugin-stealth（Puppeteer/Playwright 通用）：模块化 evasion 集合，每个 evasion 独立插件可开关（`enabledEvasions.delete(...)`）；技巧上用 ES6 Proxy 过 `instanceof` 检测、proxy 原始 window 而非 mock；每个 evasion 配 before/after 测试（stealthtests/），用 bot.sannysoft.com 全绿做回归门禁。
3. rebrowser-patches（2024+ 前沿）：直接 patch puppeteer/playwright 源码堵协议层泄漏：
   - `Runtime.Enable` fix，三种模式：`addBinding`（默认，主世界建 binding 拿 contextId，对现有代码零侵入）/ `alwaysIsolated`（isolated world 执行，防 MutationObserver 探测但拿不到主世界变量）/ `enableDisable`（快开快关抢 contextId，有短暂窗口期）。
   - `sourceURL` 泄漏：`page.evaluate` 默认带 `//# sourceURL=pptr:...` → 改为通用名。
   - utility world 名 `__puppeteer_utility_world__` → `util`。
   - 提供 drop-in 包 rebrowser-puppeteer / rebrowser-playwright，用 npm alias（`"playwright": "npm:rebrowser-playwright@^x"`）零改码接入；`npx rebrowser-patches patch/unpatch` 可逆。
   - 全部开关走环境变量（`REBROWSER_PATCHES_RUNTIME_FIX_MODE=0` 可临时关掉调试），支持运行时切换。
   - 自测站 bot-detector.rebrowser.net 做验收。

**共同原则**：JS 注入越少越好——Proxy/defineProperty 改写本身可被检测；这是猫鼠游戏，目标是让检测成本高到不可行，而非绝对不可检测。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **分级策略（按优先级）**：① 自家环境：让 WAF/Bot 防御对测试账号/IP/测试 token 开旁路（如 Turnstile 测试密钥、Cloudflare allowlist）——最稳、零维护；② 预发/生产监控类 e2e：用 rebrowser drop-in 包 + 住宅代理出口；③ 第三方站点（支付/SSO 跳转）：尽量 mock 或走 test mode，不对抗。
- **被拦截 ≠ 产品 bug**：核心流程测试若跑在有 Bot 防御的环境，要在 triage 中单独归类"bot-blocked"（特征：403/503、challenge 页 title、cf-ray 头），避免误判为回归（呼应 T07 四层归因）。
- **断言层面**：流程被 challenge 页打断时，里程碑断言应识别"出现了非预期页面"并给出截图 + `cf-ray`/trace-id，加速定位。
- **多控件按序操作不受影响**：stealth/CDP patch 均在浏览器启动与协议层，测试脚本（locator、点击、输入序列）零改动——npm alias 方案保证用例代码不感知。
- **调试陷阱**：开 `Runtime.Enable` fix 后 Playwright `page.pause()`/inspector 失效，调试时设 `REBROWSER_PATCHES_RUNTIME_FIX_MODE=0`；`npm install` 会覆盖 patch，需 postinstall 重打或直接用 drop-in 包。

## 4. token 效率要点

- stealth 配置一次收敛为 fixture（browser launch 层），用例层零 token 开销。
- 验收用公开检测页（sannysoft / rebrowser-bot-detector）截图 + VLM 读结果，替代人工逐条对指纹，单次验证成本低。
- 失败样本归档"challenge 页特征库"，后续 AI triage 直接匹配归类，不复读全 DOM。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 工具：`rebrowser-patches` / `rebrowser-playwright`（drop-in）、`puppeteer-extra-plugin-stealth`（模块化 evasion）、`undetected-chromedriver`（Selenium 系）、`patchright`（Playwright 泄漏修补另一实现）、`brotector`（检测测试集）。
- 验收页：bot.sannysoft.com、bot-detector.rebrowser.net、arh.antoinevastel.com/bots/areyouheadless。
- 模式：npm alias 零侵入替换；env 变量运行时开关 patch；evasion 级 before/after 测试；bot-blocked 独立 triage 分类。
- 骨架：
  ```jsonc
  // package.json：alias 替换，用例代码不改
  { "dependencies": { "playwright": "npm:rebrowser-playwright@^1.52.0" } }
  ```
  ```bash
  # 或源码 patch（npm install 后需重打）
  npx rebrowser-patches@latest patch --packageName playwright-core
  REBROWSER_PATCHES_RUNTIME_FIX_MODE=0 npx playwright test --debug  # 调试时关 fix
  ```

## 6. 参考来源

- https://github.com/rebrowser/rebrowser-patches（+ rebrowser.net blog: Runtime.Enable CDP detection fix）
- https://github.com/berstend/puppeteer-extra/tree/master/packages/puppeteer-extra-plugin-stealth
- https://github.com/ultrafunkamsterdam/undetected-chromedriver
- DataDome: How New Headless Chrome & the CDP Signal Are Impacting Bot Detection
