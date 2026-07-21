# T06 · token 高效的 AI 测试：DOM 压缩 / Set-of-Mark / 元素裁剪

## 1. 一句话结论

给 LLM 的页面观察应是"可访问性树 × 可见性 × 可交互性"三重过滤后的索引化元素清单 + 步骤间 diff，截图 SoM 只作兜底；浏览器侧工程（browser-use）证明该管线可把 token 降一个数量级且不丢定位精度。

## 2. 核心方法（要点式）

### Set-of-Mark（Microsoft, arXiv:2310.11441）
- 用现成分割模型（SEEM/SAM）把图像切块，叠加数字/字母/框等 mark，让 LMM 按 mark 引用目标 → 零样本视觉 grounding 超过全微调 SOTA（RefCOCOg）。
- 迁移到 Web：不必跑 SAM，直接用 DOM 算出的交互元素 bbox 在截图上叠编号 = 低成本 SoM。

### Agent-E（arXiv:2407.13032）
- 分层架构：planner 拆任务 → browser agent 执行 primitive skills。
- **DOM 蒸馏 + 去噪**：只保留与任务相关的元素与属性，扁平化输出。
- **change observation**：动作后只上报"页面发生了什么变化"（DOM diff），而非全量状态 → 省 token 且防 agent 迷失。

### browser-use DomService（源码，v1 工程实现）
- 三源合并（CDP 并行，10s 超时 + 2s 重试）：`DOM.getDocument`（结构）+ `Accessibility.getFullAXTree`（每 frame 的 role/name）+ `DOMSnapshot.captureSnapshot`（computed styles/bounds/paint order）。
- 可见性过滤：`display/visibility/opacity` CSS 判定 + 视口相交（阈值 1000px），逐 frame 叠加 scroll 偏移。
- 可交互判定：tag/role 启发式 + CDP `getEventListeners` 检测 JS 点击监听（页面 >10k 元素时跳过以保性能）。
- 隐藏内容不塞进 prompt：iframe 内隐藏交互元素只给 hint（tag/text/需滚动几屏），上限 10 条。
- 资源上限：iframe 数量 ≤100、深度 ≤5；跨域 iframe 仅可见且 ≥50px 才展开；文本截断 40 字符。
- `DOMTreeSerializer.serialize_accessible_elements(previous_cached_state)`：带上一状态缓存的增量序列化 = change observation 落地。
- 全链路计时埋点（每步 ms 级 breakdown），便于定位观察构建的性能热点。

## 3. 对"按序操作 UI 控件的核心流程测试"的落地启示

- **观察层标准化**：每步产出 `[index] role "name" (key attrs)` 清单 → 计划器只回 index；runner 用 index→backendNodeId 的 selector_map 执行真实点击（与 T05 自愈定位器串联：index 解析失败时回退多策略定位）。
- **change observation 即断言信号**：每步操作后做 DOM diff，断言"预期变化出现"（对应 T04 的里程碑断言），比整页快照断言省 token 且更抗噪。
- **低 token 模式**：只给视口内（+阈值）元素，屏外交互内容以"向下滚动 N 屏有 X 控件"的 hint 表示；长流程中 token 随步骤近似常数增长而非线性。
- **SoM 作兜底通道**：a11y 树不足（canvas、无名 SVG 图标、复杂自绘组件）时，截屏 + DOM bbox 编号叠加，让 VLM 按编号指认，再映射回元素执行。
- **分层计划**：长流程由 planner 产出步骤序列，每步执行后只看 diff 决定是否纠偏，减少全程持有完整历史。

## 4. token 效率要点

1. 只发"可访问 + 可见 + 可交互"元素，原始 HTML/全 AX 树绝不进 prompt。
2. 元素用编号引用：动作指令 = `click [12]`，几个 token 完成定位。
3. 步骤间发 diff 不发全量；文本属性截断（≤40 字符）。
4. 屏外内容降级为计数式 hint；iframe/shadow DOM 设数量与深度上限。
5. 性能护栏：大页面（>10k 元素）跳过昂贵的监听器枚举；CDP 调用并行 + 超时重试。
6. 观察构建计时埋点：序列化耗时长会拖慢每步循环，需可观测。

## 5. 可复用清单

- 工具：CDP `Accessibility.getFullAXTree` / `DOMSnapshot.captureSnapshot` / `Runtime.evaluate(includeCommandLineAPI)`；microsoft/SoM；EmergenceAI/Agent-E；browser-use `dom/` 模块。
- 模式：index→element selector_map；三重过滤管线；previous-state 缓存做增量序列化；隐藏内容 hint（tag/text/pages）；上限配置表。
- 代码骨架（伪码）：
  ```
  obs = merge(DOM.getDocument, AXTree(per frame), Snapshot(styles+bounds))
  els = obs.filter(visible(viewport+threshold) && interactive(tag|role|jsListener))
  prompt = serialize(els).diff(previous_obs)   # [i] role "name" attrs
  action = llm(prompt)                          # {"click": 12}
  selector_map[12].click()                      # backendNodeId → 真实控件
  ```

## 6. 参考来源

- Set-of-Mark Prompting：https://arxiv.org/abs/2310.11441 （代码 github.com/microsoft/SoM）
- Agent-E：https://arxiv.org/abs/2407.13032 （代码 github.com/EmergenceAI/Agent-E）
- browser-use DOM 服务源码：github.com/browser-use/browser-use `browser_use/dom/service.py`
