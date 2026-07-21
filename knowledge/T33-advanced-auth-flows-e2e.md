# T33 · 高级认证流程 e2e：OAuth2/OIDC、WebAuthn/Passkeys、MFA、跨域 SSO

## 1. 一句话结论

认证类 e2e 的总原则是"**登录只做一次、会话随处复用、因子各层模拟**"：真实 IdP 走通一次授权码流程存 storageState，其余用例全部注入会话；Passkeys 用虚拟认证器（Playwright 原生 `context.credentials` 或 CDP WebAuthn 域）；MFA 用确定性因子（TOTP 密钥算码 / 测试收件箱 API 取码），绝不把不可控真实因子放进 CI。

## 2. 核心方法（要点式）

### OAuth2/OIDC 授权码流程自动化（三档抉择）
- **档 A·真实 IdP + UI 登录一次**：setup project 走完 code flow（填 IdP 表单→redirect_uri 回跳→`waitForURL` 到最终落地 URL 确认 cookie 齐→存 storageState）。所有测试 project 用 `dependencies: ['setup']` + `storageState` 复用。
  - 铁律：不自动化 Google/Microsoft 等生产 IdP 登录（bot 检测 + ToS），用 Keycloak/Auth0/Okta 的**测试租户/测试用户**或自建 IdP。
- **档 B·API 取 token 注入**：测试租户开 ROPC（Resource Owner Password）或 client credentials，`APIRequestContext.post(token_endpoint)` 拿 token 后 `request.storageState()` 落盘；或 `context.addCookies()` / `addInitScript` 写 localStorage。最快最稳，但不覆盖 IdP 的 UI 跳转链路。
- **档 C·Mock 授权服务器**：可预测 HTTPS issuer + 自控 dummy 用户（如 dummyoauth / MSW 拦截 IdP 端点 / oidc-provider 起本地实例），用于负面分支（过期 code、state 不匹配、nonce 错误）与离线 CI。
- 取舍：**登录链路本身是黄金旅程 → 档 A 保留 1~2 条；其余 99% 用例走 B/C**。PKCE 无需特殊处理——自动化就是真实浏览器，code_verifier 由前端 SDK 自理。

### WebAuthn / Passkeys 模拟
- **Playwright 原生**（新 API，免 CDP）：`browserContext.credentials` 即虚拟认证器。
  - 后端已预置 passkey → `context.credentials.create(rpId, {id,userHandle,privateKey,publicKey})` + `credentials.install()` 直接播种，放在 `context` fixture override 里（passkey 不能走 storageState，必须命令式注入）。
  - 未预置 → setup project 里 `credentials.install()` 后走应用注册流程，`credentials.get({rpId})` 读回含私钥的凭证存 `playwright/.auth/passkey.json`，后续每个 context 再 create+install。私钥文件严禁入库。
- **CDP WebAuthn 域**（跨浏览器/更细控制，实验性）：`WebAuthn.enable` → `addVirtualAuthenticator(options)` → 交互 → `getCredentials` 回读。
  - `VirtualAuthenticatorOptions`：protocol(u2f/ctap2)、transport(usb/nfc/ble/cable/internal)、hasResidentKey、hasUserVerification、automaticPresenceSimulation。
  - 负面测试旋钮：`setUserVerified(false)`（UV 失败）、`setAutomaticPresenceSimulation(false)`（UP 超时挂起）、`setResponseOverrideBits({isBogusSignature,isBadUV,isBadUP})`（伪造签名/坏标志位）、`setCredentialProperties({backupEligibility,backupState})`（可同步 passkey 的 BE/BS 断言）。
  - 事件 `credentialAdded/credentialAsserted` 可断言"注册/断言确实发生"。

### MFA 环节 interceptor
- **TOTP**：CI 注入种子密钥，测试内用 otplib/speakeasy 现算 6 位码（`authenticator.generate(secret)`），与服务器同算法 → 完全确定性。注意时钟漂移，必要时 `clock` fixture 固定时间。
- **SMS/Email OTP**：测试收件箱服务（Mailosaur/Mailsac/mailhog/自托管 SMTP API），轮询 API 取最新邮件/短信正则提码；`expect.poll` 收敛等待。生产环境绝不用真实手机号。
- **测试旁路**：测试环境配置"固定万能验证码"或 rate-limit 豁免白名单，作为兜底档（需在测试配置而非产品代码里实现）。

### 跨域 SSO 会话编织
- storageState 覆盖 cookies/localStorage/IndexedDB；**sessionStorage 不持久化**——用 `page.evaluate` 导出 JSON，`addInitScript` 按 hostname 回填。
- 多角色/多租户同测：多 BrowserContext 各挂不同 storageState 文件（admin.json/user.json），互不影响；setup project 串行产出多个角色文件。
- 跨子域 SSO：IdP 域 + 应用域的 cookie 都会被 storageState 捕获，天然绕开第三方 cookie 限制；注意 SameSite/Domain 属性是否依赖真实跳转设置——依赖时用档 A 走一遍。
- 过期治理：状态文件写入 `outputDir`（每次运行自动清理）或加 TTL 校验；失败时归因"认证过期"而非用例失败。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- 登录是多控件按序流程的特例（填表单→点提交→等 redirect→断言落地态），其**就绪信号**是"最终 URL + 关键 UI 元素可见"，不是某个中间跳转——`waitForURL` 指到终点再存状态。
- 核心流程测试不应被认证前置拖慢/拖脆：**认证是 setup 不是 test**；把"按序点击输入"的预算花在业务路径上，认证路径只留 1~2 条端到端。
- 负面认证分支（错 OTP、过期 code、WebAuthn 拒绝）同样是按序流程：每步断言错误提示控件出现，用虚拟认证器的失败旋钮而非真实硬件制造。
- 步骤级分层：原子步（填码/点"验证"）→ 任务步（完成 MFA 挑战）→ 场景步（登录并进入 dashboard），MFA 任务步封装为可复用 fixture，业务用例按需组合。

## 4. token 效率要点

- 认证状态物化为文件（storageState/passkey.json），AI/脚本均无需重复观察登录页 → 每用例省一整段页面快照。
- setup project `dependencies` 声明式复用，AI 生成用例时只需引用"已登录"前提，不必生成登录步骤。
- 失败归因标签化（auth-expired / otp-timeout / idp-blocked），避免把整段 trace 喂给 AI 排查。
- Mock IdP 的响应体固定短小，HAR/MSW 回放 token 消耗远低于真实 IdP 重页面。

## 5. 可复用清单

**工具**
- Playwright：`context.credentials`（passkey 原生 API）、`storageState`、setup project `dependencies`、worker 级 `workerStorageState` fixture（parallelIndex 分账号）、`expect.poll`
- CDP：`WebAuthn.addVirtualAuthenticator` / `setUserVerified` / `setResponseOverrideBits`
- TOTP：otplib / speakeasy；测试收件箱：Mailosaur / mailhog / Mailsac；Mock IdP：dummyoauth / oidc-provider / Keycloak 测试 realm

**代码骨架**
```ts
// setup：登录一次存状态
setup('authenticate', async ({ page }) => {
  await page.goto('/login');
  await page.getByLabel('Email').fill(user.email);
  await page.getByLabel('Password').fill(user.password);
  await page.getByRole('button', { name: 'Sign in' }).click();
  await page.waitForURL('**/dashboard');            // 终点就绪信号
  await page.context().storageState({ path: authFile });
});

// passkey 播种 fixture
export const test = base.extend({
  context: async ({ context }, use) => {
    const cred = JSON.parse(fs.readFileSync('playwright/.auth/passkey.json', 'utf8'));
    await context.credentials.create(cred.rpId, cred);
    await context.credentials.install();
    await use(context);
  },
});

// TOTP 确定性取码
const code = authenticator.generate(process.env.TOTP_SECRET);
await page.getByLabel('Verification code').fill(code);
await page.getByRole('button', { name: 'Verify' }).click();
```

**模式**
- 认证三档：UI 一次（链路验证）/ API 注入（速度）/ Mock IdP（负面+离线）
- MFA 三档：TOTP 算码 / 收件箱 API 取码 / 测试白名单万能码
- 失败旋钮矩阵：UV×UP×signature 三比特 × 过期 code/state 错/nonce 错

## 6. 参考来源

- Playwright Authentication 官方文档（含 Passkeys/WebAuthn 原生 `credentials` API、多角色、session storage 回填）：https://playwright.dev/docs/auth
- CDP WebAuthn 域（虚拟认证器/负面旋钮）：https://chromedevtools.github.io/devtools-protocol/tot/WebAuthn/
- 生态模式检索（testdino 5 模式、currents.dev 认证完全指南、dummyoauth Mock AS 实践）：DuckDuckGo 检索 "playwright oauth2 oidc login flow e2e test automation"
