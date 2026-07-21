# e2e-ui-testing 自学习知识库

本目录由 `loop.sh` 驱动，持续学习前沿 e2e/ui 测试方案，目标是沉淀"核心功能（多控件按序点击/输入/断言）的完整、详尽、高质量且低 token 消耗"的测试方法。

- `PROMPT.md`：每次迭代的提示词模版（执行模型 opencode-go/kimi-k3）
- `STATE.md`：状态转换文档（状态机 + 当前状态 + 转换日志，日志 ≤20 行）
- `QUEUE.md`：任务队列文档（由 opencode-go/deepseek-v4-pro 维护/再生成）
- `knowledge/`：学习产出（每任务一篇 ≤120 行笔记 + INDEX.md 一行索引）
- `logs/`：运行日志

规则：任何迭代必须遵守 PROMPT.md 的 token 节约硬性规则；一次迭代只完成一个任务。
