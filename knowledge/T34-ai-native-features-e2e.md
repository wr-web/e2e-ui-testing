# T34 · AI 原生功能 e2e：LLM 不确定性断言 / RAG 回归 / prompt 基线

## 1. 一句话结论

AI 原生 UI 的 e2e 要把流程测试拆成两层：UI 编排层用 mock LLM 响应保持确定性（按序操作照常跑），内容语义层用独立 eval 流水线做"锚定关键词→embedding 相似度→LLM judge"成本梯度断言 + golden-answer 基线回归。

## 2. 核心方法（要点式）

**LLM 输出断言谱系（promptfoo 分类法）**
- 确定性（0 成本）：`contains` / `regex` / `is-json` / JS·Python 自定义函数 → 关键词锚定首选。
- 语义相似度（低成本）：`similar` 用 embedding 余弦相似度 + `threshold`（0~1）。
- 模型评分（高成本）：`llm-rubric`（自定义准则）、`factuality`（对参考答案一致性）、`g-eval`（CoT 打分）、`answer-relevance`。
- 比较类：`select-best` / `max-score` 多输出择优，适合 A/B prompt 回归。
- pass/score 语义陷阱：无 threshold 时 PASS 只看 grader 的 pass 字段；有 threshold 时需 `pass===true 且 score>=threshold`——评分型断言必须显式设 threshold，否则"低分也 PASS"。
- judge 可复现性：grader 固定 `temperature=0`；思考型 judge 设 `showThinking:false` 只取最终 content；可用 `--grader` / `defaultTest.options.provider` 全局替换评委模型。

**RAG 检索回归三件套（context-based）**
- `context-recall`：ground truth 是否出现在检索上下文中（查全）。
- `context-relevance`：上下文与 query 相关度（查准）。
- `context-faithfulness`：答案是否被上下文支撑（防幻觉）。
- 上下文注入两法：静态 `vars.context`（固定语料）；动态 `contextTransform`（JS 表达式从 provider 响应提取，如 `output.citations.join("\n")`），处理顺序 `transformResponse → transform → contextTransform`。
- 排序回归：固定 query 集 + 断言 top-k doc ID 集合/次序（确定性断言），语义指标只做阈值兜底。

**prompt 回归与 golden 基线（DeepEval 模式）**
- `LLMTestCase(input, actual_output, expected_output)` + `GEval(criteria, evaluation_params, threshold)` + `assert_test`，pytest 风格 `deepeval test run` 直接进 CI。
- golden dataset 版本化（`EvaluationDataset(goldens=[Golden(input=...)])`），prompt/模型变更 → 同一 dataset 重跑 → 逐 case 对比红绿抓回归。
- 多轮：`ConversationalTestCase(turns=[...])` 覆盖对话流程。
- 组件级：`@observe` tracing 把 retriever/generator/tool 拆成 span，指标挂到单个 span（如只对 generate 挂 AnswerRelevancy），定位"检索烂 vs 生成烂"。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **分层隔离不确定性**：按序点击/输入/断言的主流程 e2e 用 `page.route` 拦截 LLM 接口回固定响应（流式用 fulfilled SSE 串），流程断言保持 100% 确定性；真实模型语义质量交给独立 eval job，两者互不污染 flaky 率。
- **AI 步骤的 gate 断言降级**：流程中必须经过 AI 输出才能继续后续 UI 步骤时（如"生成摘要→点发布"），gate 用确定性锚（JSON schema 校验 + 1~2 个必含关键词 + 长度区间），语义评分异步离线算，不阻塞流水线。
- **流式输出断言**：先等"流结束信号"（停止动画消失 / stop 按钮还原 / `data-streaming=false`），再抓全文做锚定断言；禁止对半途快照断言。
- **RAG 型 UI（搜索+问答面板）**：UI 层断言引用卡片数量、引用链接可点（确定性）；检索质量用固定 query 集 nightly 跑 context-recall/relevance 阈值，跌基线报警而非阻塞 PR。
- **prompt 变更的回归门禁**：system prompt 文件纳入版本控制，diff 触发 golden dataset eval；通过率跌幅 >5% 或关键 case 翻红 → 阻断合并。
- **失败定位**：组件级 span 指标思想可映射到 UI 流程——AI 功能失败时区分"检索空结果 / 生成偏离 / 渲染错误"三类，分别锚定网络响应、文本内容、DOM 状态。

## 4. token 效率要点

- 断言成本梯度：**能 contains 不 similar，能 similar 不 rubric**；judge 类断言单条成本是 embedding 的 10~100 倍。
- CI PR 门禁只放确定性断言；model-graded 全量放 nightly，或按 `--last-failed`/变更抽样跑。
- judge `temperature=0` + 结果缓存（promptfoo 内置 cache、DeepEval 本地 JSON 快照）避免重复评分。
- golden dataset 小样本高覆盖：每条核心流程 3~5 个代表性输入（正常/边界/对抗），优于大样本全量。
- 自定义 `rubricPrompt` 合并多条准则为一次 judge 调用（计分制 rubric），N 条准则只花 1 次 token。

## 5. 可复用清单（工具 / 模式 / 代码骨架）

- 工具：**promptfoo**（YAML eval + CI + red team）、**DeepEval**（pytest 风格 + 组件 tracing + Confident AI 回归看板）、**RAGAS**（RAG 指标 + 合成测试集）、**Playwright `page.route`**（mock LLM/SSE 响应）。
- 模式：双层断言（UI 确定 + 语义异步）、断言成本梯度、golden dataset 版本化回归、组件级 span 归因、judge temperature=0 可复现。

```yaml
# promptfoo: prompt 回归骨架
prompts: [file://prompt_v2.txt]
providers: [openai:gpt-x]
defaultTest:
  options: { provider: openai:gpt-x }  # 固定 judge
tests:
  - vars: { question: "退货政策?" }
    assert:
      - type: contains
        value: "30 天"                      # 锚定，0 成本
      - type: similar
        value: "购买后 30 天内可退货"
        threshold: 0.75                    # embedding 兜底
      - type: factuality
        value: "退货窗口为 30 天"           # judge 裁决
        threshold: 0.8
```

```python
# DeepEval: golden 基线骨架
def test_summary_quality():
    metric = GEval(name="Summary", criteria="actual_output 覆盖 expected_output 的关键事实",
                   evaluation_params=[SingleTurnParams.ACTUAL_OUTPUT, SingleTurnParams.EXPECTED_OUTPUT],
                   threshold=0.7)
    case = LLMTestCase(input=q, actual_output=app.generate(q), expected_output=golden[q])
    assert_test(case, [metric])
```

```ts
// Playwright: mock LLM 让主流程 e2e 确定性
await page.route('**/api/chat', r => r.fulfill({
  contentType: 'text/event-stream',
  body: 'data: {"delta":"退货窗口为 30 天。"}\n\ndata: [DONE]\n\n',
}));
// 之后按序操作 + web-first 断言照常跑
```

## 6. 参考来源

- promptfoo model-graded metrics: https://www.promptfoo.dev/docs/configuration/expected-outputs/model-graded/
- DeepEval getting started: https://deepeval.com/docs/getting-started
- RAGAS get started: https://docs.ragas.io/en/stable/getstarted/ （指标概念见 concepts 页）
