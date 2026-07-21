# T09 · opencode 源码分析：agent 项目的测试体系设计对测试框架的启发

## 1. 一句话结论

opencode（anomalyco/opencode，bun monorepo）的测试体系靠四件事做到大规模低 flaky：**领域分目录 + 仓内测试规约（test/AGENTS.md）+ asyncDispose 隔离 fixture + "等待就绪信号而非 sleep" 的同步纪律 + 录制回放式假 LLM server**，全部可直接平移到 UI 核心流程测试。

## 2. 核心方法（要点式）

- **结构**：`packages/opencode/test/` 按领域分 30+ 子目录（agent/tool/session/mcp/lsp/permission/cli/snapshot/fixture/fake…），关键词可定位，无需通读。
- **仓内测试规约**：`test/AGENTS.md` 就放在测试目录里，写明 fixture 用法、Effect 测试模式、反模式清单——AI agent 写测试时先读这一篇即守规约（元启发：把测试约定做成"离代码最近的可执行文档"）。
- **tmpdir fixture**：`await using tmp = await tmpdir({ git, config, init, dispose })`
  - 基于 `Symbol.asyncDispose`，出作用域自动清理；
  - `config` 注入 opencode.json、`init` 返回 `tmp.extra` 传递种子数据、`dispose` 自定义清理；
  - 系统临时目录 + `opencode-test-` 前缀，路径经 realpath/null-byte 清洗（CI 防御）。
- **Effect 测试三层**：`const it = testEffect(Layer...)`
  - `it.effect`：TestClock/TestConsole，纯逻辑、确定性、极快；
  - `it.live`：真实时间/文件 mtime/git/子进程；
  - `it.instance`：live + 作用域内临时实例目录。大多数集成测试用 `it.live`。
- **部分 mock 用 `Layer.mock`**：只实现关心的方法，未实现方法被调用即抛 `UnimplementedError`——意外调用"响亮失败"，天然做失败定位。
- **反 flaky 同步纪律（最有价值）**：
  - 反模式：`Effect.sleep(N)`/`setTimeout` 等并发就绪——与调度器赛跑，CI 慢机上必 flake（仓内引用 PR #27622 实例）；
  - 正解：等**已发布的就绪信号**：`pollWithTimeout(谓词, msg)`、`awaitWithTimeout`、`llm.wait(n)`（假 LLM 收到 n 次 HTTP 调用）、`SessionStatus.get()` 可观测 busy/idle、`BackgroundJob.wait`、bus 订阅 + `Latch`、`Deferred.await` + 超时；
  - 仅三种情况允许固定 sleep：sleep 本身就是被测对象（debounce/throttle）、越过时间戳精度边界、刻意构造时序竞争回归。
- **假 LLM server + 录制**：`test/lib/llm-server.ts` + `test/fixtures/recordings/session`，CI 中零 token 成本、确定性回放。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **把 sleep 全部换成"就绪信号轮询"**：UI 流程每步之后不等固定毫秒，而是 `pollWithTimeout` 应用层信号——不仅等元素可见，还等 store 状态 idle / 请求计数达标 / WebSocket 消息到达（对应 llm.wait(n) / SessionStatus 模式）。这是 T07 flaky 治理在"应用语义层"的延伸。
- **fixture 即隔离**：照搬 `await using` 骨架——每个用例/场景一个隔离上下文（browser context + 种子数据 + 临时目录），作用域结束自动清理；`init` 钩子返回 `extra` 传递账号/数据 ID，避免全局共享态。
- **失败响亮的部分 mock**：流程测试中 mock 第三方（支付/短信/OAuth）时只 stub 用到的方法，其余调用直接抛错——比全量 stub 更早暴露"流程走偏"。
- **effect/live 分层 = 测试金字塔纪律**：时序无关的流程逻辑（数据准备、断言计算）跑在 TestClock 确定性层；只有真实渲染/真实网络的最小子集走 live，控制 flaky 表面积。
- **录制回放降本**：HAR/会话录制（衔接 T08）+ 假后端，让按序流程在 CI 无外部依赖、零 token 重跑。
- **给 AI 的测试规约放仓内**：在 e2e 目录放一份 AGENTS.md（fixture 用法、禁 sleep、定位器优先级），AI 生成用例时守规约、少返工。

## 4. token 效率要点

- 规约文档就近放（test/AGENTS.md）：agent 读 1 篇本地文档即守全部约定，省去扫库；本次研究 3 次 webfetch 即定位全部关键信息，得益于领域分目录 + 规约文档。
- 录制回放 fixture：CI 回放不消耗 LLM token；仅录制时一次性付费。
- `Layer.mock` 省 stub 代码量：生成/维护 mock 的 token 同步下降。
- 反模式清单（"禁 sleep"等）写进规约：减少 AI 产出需回炉的 flaky 代码，避免调试 flake 的高额 token 消耗。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- **隔离 fixture 骨架**（可直接平移到 Playwright/Node）：

```ts
async function tmpenv(opts?: { seed?: (dir: string) => Promise<unknown> }) {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), "e2e-"))
  const extra = await opts?.seed?.(dir)
  return {
    path: dir, extra,
    async [Symbol.asyncDispose]() { await fs.rm(dir, { recursive: true, force: true }) },
  }
}
// await using env = await tmpenv({ seed: seedData })
```

- **就绪信号轮询**（替代一切固定 sleep）：

```ts
async function pollWithTimeout<T>(fn: () => Promise<T | undefined>, msg: string, ms = 5000): Promise<T> {
  const t0 = Date.now()
  for (;;) {
    const v = await fn(); if (v !== undefined) return v
    if (Date.now() - t0 > ms) throw new Error(msg)
    await new Promise(r => setTimeout(r, 50))
  }
}
```

- **请求计数同步**（llm.wait(n) 的 UI 版）：测试内拦截计数 `await waitForRequests(page, n)`，确认步骤副作用已落库再进下一步。
- **规约清单**（放进 e2e/AGENTS.md）：禁固定 sleep；定位器优先级；fixture 必用 `await using`；mock 只 stub 所需方法。
- 模式关键词：`Symbol.asyncDispose` fixture、`pollWithTimeout`、可观测状态（busy/idle）、`Layer.mock` 式部分 mock、录制回放 fake server。

## 6. 参考来源

- 仓库主页（结构/技术栈）：https://github.com/anomalyco/opencode （dev 分支）
- 测试目录全貌（领域分目录、fixture/fake/recordings）：https://github.com/anomalyco/opencode/tree/dev/packages/opencode/test
- 仓内测试规约（fixture/Effect 模式/反 sleep 纪律）：https://raw.githubusercontent.com/anomalyco/opencode/dev/packages/opencode/test/AGENTS.md
