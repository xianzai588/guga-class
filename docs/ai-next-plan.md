# 咕嘎下一阶段计划：Guga Agent Skills & Dynamic Context Engine 1.0

> 状态：**下一阶段规划提案**（对照基线：`main` `fda5769` / `ai42/visual` `b746efa`，2026-12-17）  
> 效力说明：本文档为 AI 4.1 统一架构与 `ai42/visual` 之后的下一阶段架构方向与演进计划，**尚未在咕嘎中实现，也尚未验证实际成本、延迟与成功率**。当前正式实现与验收仍以 [AI 4.1 计划](ai-4.1-plan.md)、[正式架构](ai-architecture.md) 与 [公开验收规范](ai-acceptance.md) 为准。  
> 配套文档：[参考规范与文献](ai-next-references.md) · [文档索引](README.md)

---

## 0. 核心方向：按需渐进披露（Progressive Disclosure）

此前开发重点是让 AI 拥有能力（统一运行时、生成式 UI 语言、联网、文件、MCP、分层记忆）。下一阶段的核心升级方向是：**让 AI 自己发现能力、选择能力、组合能力**——采用按需加载提示词与动态上下文（Progressive Disclosure），而不是把所有能力说明和工具定义一次性塞进系统提示词。

这一升级与现代 Agent Skills 及动态工具发现的核心思想一致，但必须坚守三条边界：

1. **不要为了实现 Skills 再造一套强制工作流**：保留模型直接回答的权利，简单任务不应被迫绕路。
2. **保留单一通用生成引擎**：所有可视化能力模块继续共用同一个 `Guga Lang` 解释器与组件注册中心，不拆出多套引擎或固定模板。
3. **保留宿主不可突破的安全边界**：Skill 加载只提供任务指引与参考资料，绝不直接赋予操作权限或扩大隐私授权。

---

## 1. 成熟 Agent 的三级按需加载模型

对照 [Agent Skills 开放规范](https://github.com/agentskills/agentskills)、[Claude Agent Skills](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)、[OpenAI Skills](https://developers.openai.com/api/docs/guides/tools-skills) 与 [OpenAI Tool Search](https://developers.openai.com/api/docs/guides/tools-tool-search)，成熟 Agent 通常采用三级按需加载机制，使 Agent 可以拥有大量能力而无需在每轮对话中通读全部完整说明：

```text
L1 · 常驻核心指令（每轮加载）
  身份、回答原则、安全边界、有限常驻用户偏好、可用能力目录（短索引）
    │
    ▼  模型自主理解任务，判断所需额外能力（简单任务可直接回答）
L2 · Skill 能力说明（按需加载）
  可视化 / 联网研究 / 文件分析 / 学习规划 / 数据分析 / 记忆管理 …
    │
    ▼  需要更细语法、属性或外部定义时进一步按需读取
L3 · 详细参考与工具（进一步按需读取）
  组件属性、计算方法、协议文档、文件内容、工具 Schema、专业资料
    │
    ▼
执行任务并交付回答
```

---

## 2. 当前实现盘点与核心问题

核对 `main`（`fda5769`）与 `ai42/visual`（`b746efa`）分支的 [handbook.dart](../lib/features/ai/generative_ui/lang/handbook.dart)、[agent.dart](../lib/features/ai/agent.dart) 及 [skills.dart](../lib/features/ai/skills.dart)，当前已具备分层提示词基础，但仍属于**按容量静态裁剪**，尚未做到**按任务自主加载**：

1. **提示词按上下文预算而非任务需求加载**
   - [handbook.dart](../lib/features/ai/generative_ui/lang/handbook.dart) 定义了 `enum HandbookLevel { full, reference, core }`。
   - [agent.dart](../lib/features/ai/agent.dart#L445) 默认发送 `HandbookLevel.full.compose(dynamicLayer)`，仅在上下文窗口不足时才回退至 `HandbookLevel.reference` 或 `HandbookLevel.core`（[agent.dart](../lib/features/ai/agent.dart#L497)）。
   - `ai42/visual` 分支中 `handbook.dart` 已接近万字规模（源码约 7.8K 字符）。虽然固定前缀有利于部分接口的 Prompt Cache，但并非所有供应商与中转接口都支持缓存，且大量无关说明仍会增加上下文干扰；随着未来组件和工具持续增加，继续膨胀单份常驻手册不可持续。

| 用户问题 | 当前可能加载的说明 | 实际需要 |
|---|---|---|
| 你好 | 完整 UI 手册 | 基本回答原则 |
| TCP 协议 | 完整 UI 手册 | 时序图、流程图说明 |
| 动态规划 | 完整 UI 手册 | 状态表、分步演示、计算 |
| 帮我分析考试安排 | 完整 UI 手册及业务工具 | 课表、考试、时间规划 |
| 分析一份 PDF | 完整 UI 手册及文件工具 | 文件解析、引用、必要图表 |

2. **现有 `AiSkill` 是关键词业务路由，而非 Agent Skill**
   - [skills.dart](../lib/features/ai/skills.dart) 中的 `AiSkill` 通过 `route` / `_match` 基于用户输入关键词选定单一技能，同时把业务提示词（`prompt`）、工具白名单（`allowed`）、步数上限（`maxSteps`）和变更权限（`needsConfirm`、`permits`）耦合在同一个枚举中。
   - 这种机制适合明确的快捷入口与权限边界，但不等同于模型自主发现与自由组合的 Agent Skills。

---

## 3. Guga Skill Engine：概念解耦与职责边界

核心转变是从「程序按关键词把问题分进某个固定技能」升级为「模型理解问题后自主加载一个或多个能力说明并自由组合」：

| 维度 | 传统 Skill（程序选择） | Agent Skill（模型自主选择） |
|---|---|---|
| 触发方式 | 用户输入 → 关键词匹配 | 用户输入 → 模型理解任务 |
| 技能数量 | 选定一种技能 | 发现需要的能力，加载 0 个、1 个或多个 Skill |
| 执行方式 | 执行固定流程并输出结果 | 自由组合能力与工具并执行 |

规划逐步将现有 `AiSkill` 业务快捷入口/路由与真正的 Agent Skills 分离，清晰界定六类核心概念的职责：

| 类型 | 职责 |
|---|---|
| `System Prompt` | 全局行为原则、回答规范与基础安全说明 |
| `Skill` | 告诉模型怎样更好地完成某类任务（方法、结构、表达指引与参考入口） |
| `Tool` | 提供真实执行能力（查询、计算、检索、读页、读文件、MCP 等） |
| `Memory` | 提供用户相关背景、偏好与历史上下文 |
| `Resource` | 提供按需读取的详细参考资料（组件属性、协议说明、文档片段等） |
| `Policy` | 宿主强管控边界，决定什么操作与数据流向允许执行（如 [capabilities.dart](../lib/features/ai/security/capabilities.dart)、[memory_policy.dart](../lib/features/ai/security/memory_policy.dart)、[repair_privacy.dart](../lib/features/ai/security/repair_privacy.dart)） |

**硬性解耦原则**：
- Skill **不应该**决定模型能不能思考（思考强度仍由模型适配层与用户配置管理）。
- Skill **不应该**直接赋予工具调用、写入或外发权限（所有执行与外发仍受宿主 `Policy` 约束）。

---

## 4. 生成式 UI 能力模块化

生成式 UI 尤其适合渐进式披露架构。规划将现有完整 `Guga Lang` 手册拆分为 **1 个常驻核心模块 + 5 个按需能力模块**：

| 模块 ID | 加载策略 | 覆盖能力 |
|---|---|---|
| `visual-core` | **常驻（L1）** | 文字、布局、基础图表、简单控件、核心语法、何时使用可视化 |
| `visual-math` | 按需（L2/L3） | 函数绘图、数学表达式、几何平面、向量、坐标与动态参数 |
| `visual-process` | 按需（L2/L3） | 分步状态、矩阵、数组、递推、节点关系、状态转移 |
| `visual-data` | 按需（L2/L3） | 分组柱图、趋势、排名、环图、数据对比、筛选和量程 |
| `visual-structure` | 按需（L2/L3） | 时序图、流程图、层级关系、架构图、路线图 |
| `visual-freeform` | 按需（L2/L3） | 自由 SVG、动态矢量图形、自定义绘制与复杂组件组合 |

**设计约束**：
- 以上六个模块**不是六种固定回答模板，也不互斥**。模型可以在同一轮同时加载 `visual-math`、`visual-process` 与 `visual-freeform`，自由组合新的表达形式。
- 所有模块继续运行在同一个 `Guga Lang` 解释器、组件注册中心与交付检查链路上，不维护多套渲染引擎。
- **切分粒度原则（不为拆而拆）**：`visual-core` 应保留核心语法与常用组件（含 `plot` / `plane` / `tiles` / `network` 等）的精简一行速查，避免为几行基础属性付出额外往返，或导致中弱模型凭印象猜测属性而触发在线修图；按需 `visual-*` 模块重点承载占篇幅且易干扰无关任务的完整范例、排版配色细则、复杂组合套路与高频避坑指南。
- **与 L3 交付修复链路联动**：手册拆分后，[repair.dart](../lib/features/ai/generative_ui/lang/repair.dart) 发起 L3 孤立修图时，应按失败图块实际涉及的组件精准附带对应的 `visual-*` 规范片段，既避免缺少属性依据导致修不好，也不必全量重发整本手册。

---

## 5. 预期调度示例与成本模拟

### 5.1 预期调度演示（设计示意，非当前实网运行记录）

> 用户问题（联网与规划）：「根据今年比赛通知和我的空闲时间安排备赛。」

1. **模型理解任务**：识别出需要检索外部通知、核对来源、查询考试与空档，并输出可调整计划与对比视图。
2. **自主加载 Skills**：按需加载 `web-research`、`study-planning`、`visual-data`。
3. **按需调用已授权 Tools**：`web_search`、`fetch_url`、`get_exams`、`find_free_time`。
4. **最终交付**：核对官方通知来源，结合用户真实空档生成可调整的备赛计划。

> 约束：实际产品中**不能写死**上述问题与技能的映射关系；是否加载、加载哪些技能，以及是否不加载任何技能直接回答，均由模型动态决定。

### 5.2 提示词消耗模拟估算

> 注意：以下为**理论模拟值，不是咕嘎的实际 Token 测量结果**。未计入对话历史、工具返回结果及额外发现往返；动态发现可能增加模型往返次数，实际费用还受 Prompt Cache 命中率与各供应商计费策略影响。

- 假设条件：核心提示词 `1,000 Token`；已安装技能 `12` 个；每个技能简短索引 `50 Token`；每个技能完整说明 `600 Token`；本轮实际使用 `2` 个技能。
- **全部加载**：`1,000 + 12 × 600 = 8,200 Token`
- **按需加载**：`1,000 + 12 × 50 + 2 × 600 = 2,800 Token`
- **理论上下文差额**：约 `65.9%`

降低 Token 消耗并非唯一目的；更重要的是让模型集中注意力处理当前问题，减少无关协议、示例和规则对推理与表达的干扰。

---

## 6. 模型自主发现与加载机制（Dart 本地兼容层）

借鉴 [OpenAI Tool Search](https://developers.openai.com/api/docs/guides/tools-tool-search) 与 [Claude Agent Skills](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview) 的延迟加载思路，在咕嘎现有 Dart [AgentRuntime](../lib/features/ai/agent_runtime.dart) 内实现本地兼容层，不强制依赖特定供应商的专用接口、不另建独立路由模型、也不要求用户手动挑选技能。

### 6.1 内部发现与加载工具

新增以下 4 个内部工具（3 个 Skill 渐进加载工具 + 1 个动态工具发现工具）：

| 工具名 | 分类 | 用途 |
|---|---|---|
| `discover_skills` | Skill 发现 | 根据任务描述查找可用技能的简短索引与适用说明（技能规模扩大或引入用户自定义技能时启用） |
| `load_skill` | Skill 加载（L2） | 加载一个或多个指定技能的完整能力说明（支持批量传入 `ids` 数组，减少串行往返） |
| `read_skill_reference` | 参考读取（L3） | 进一步读取详细组件属性、语法细则或技术参考 |
| `discover_tools` | 工具发现 | 在宿主当前已授权范围内，发现尚未加载的工具定义与 Schema（优先覆盖工具数量多、Schema 体积大的远程 MCP 服务） |

示例调用：当模型判断需要复杂数学与过程联动图但未加载详细说明时，可单次批量调用：

```json
{
  "name": "load_skill",
  "arguments": {
    "ids": ["visual-math", "visual-process"]
  }
}
```

获取对应语法、组件属性和必要参考后，继续在当前 `AgentRuntime` 循环内生成回答。

### 6.2 防退化与兼容原则（不让简单任务变复杂）

1. **禁止强制前置搜索**：绝不在每次回答前强制执行一次 Skill 搜索。常驻精简手册（含 `visual-core`）应足够支持普通问答、简单图解和常用工具直接完成；仅当遇到复杂表达需求或当前能力说明不足时，才由模型主动加载详细 Skill。
2. **弱工具/无 Function Calling 模型兼容**：对于不支持 Function Calling 或工具调用不稳定的模型，应保留完整手册或合理降级兼容模式，避免升级后导致这些模型完全无法生成 UI。
3. **预算与往返控制**：Skill 与工具的发现/加载调用计入现有 `AgentBudget` 与可观测事件流，防止模型反复加载或耗尽轮次。

### 6.3 移动端往返延迟与多轮生命周期约束

1. **严控串行往返（移动端首字延迟优先）**：移动端用户常使用慢思考模型（实测首字耗时可达 80–135 秒，整轮硬上限 180 秒），多一次工具往返的等待体感远比少量输入 Token 更敏感。内置技能数量较少（如 ≤ 20 个）时，直接将极简 L1 目录放入常驻指令，允许模型跳过 `discover_skills` 一步直达批量 `load_skill`；常用细则尽量收拢在 L2，使绝大多数复杂任务至多只多 1 次加载往返，避免 `discover → load → read_reference` 连续多轮串行。
2. **已加载 Skill 的多轮回收与缓存平衡**：通过 `load_skill` 进入对话历史的技能正文，不应在后续换话题后长期滞留挤占窗口；需定义清晰的生命周期与折叠/失效策略（参照 [figure_context.dart](../lib/features/ai/generative_ui/figure_context.dart) 的摘要与话题边界机制），同时兼顾支持 Prompt Cache 供应商的前缀稳定性，避免在同话题内频繁改写历史前缀导致缓存失效。
3. **工具发现优先切入高收益区**：本地内置工具总数较少时，延迟加载收益有限；`discover_tools` 优先应用于工具数量庞大的远程 MCP 服务与扩展工具包，再视实测效果决定是否下沉到低频本地工具。

---

## 7. 长期记忆与历史上下文的渐进式披露

AI 4.1 已在 [memory_recall.dart](../lib/features/ai/memory/memory_recall.dart) 与 [chat_evidence.dart](../lib/features/ai/memory/chat_evidence.dart) 落地四层记忆基础。下一阶段将把 Progressive Disclosure 进一步贯穿到用户个性化与上下文读取，避免记忆增长后每轮全量注入，也减少仅靠客户端关键词匹配带来的误召回与漏召回：

| 信息类型 | 加载方式 |
|---|---|
| 用户称呼、稳定背景 | 有限常驻 |
| 通用回答偏好 | 有限常驻 |
| 学科限定偏好 | 根据适用范围使用 |
| 项目历史 | 按任务召回 |
| 历史聊天原文 | 模型按需检索 |
| 实时课表与考试 | 按需调用工具 |
| 文件与附件内容 | 按页、按段按需读取 |

当模型判断缺少用户背景或历史上下文时，可在宿主授权范围内主动发起检索，而非仅依赖客户端预先拼接。同时严守安全底线：**Skill 加载不能扩大记忆权限、课表权限或外发数据授权**。

---

## 8. 分优先级实施路线

本升级命名为 **Guga Agent Skills & Dynamic Context Engine 1.0**，按以下优先级推进：

| 优先级 | 开发内容 | 关键目标与约束 |
|---|---|---|
| **P0** | 拆分常驻提示词与按需能力说明 | 保留精简 L1 常驻核心指令与能力目录；维持无 Function Calling 模型的兼容回退 |
| **P0** | 模型自主加载 Skill | 在 `AgentRuntime` 内提供 `discover_skills` / `load_skill` / `read_skill_reference`，不强制每轮触发 |
| **P0** | Skill、工具、权限三者解耦 | 将 `AiSkill` 业务路由与 Agent Skills 逐步分离；执行权限与隐私审查统一归口宿主 `Policy` |
| **P1** | 可组合的生成式 UI 能力模块 | 落地 `visual-core` + 5 个按需视觉模块，支持自由组合并复用单一 `Guga Lang` 引擎 |
| **P1** | 动态工具发现与加载 | 提供 `discover_tools`，在宿主已授权集合内按需暴露工具 Schema，减少无关工具干扰 |
| **P1** | 按需读取记忆及历史上下文 | 允许模型在授权范围内按需检索项目历史、历史对话原文与文件分段 |
| **P1** | Skill 加载过程可观测 | 在 `AgentRun` 事件流、过程面板与评测指标中记录加载的 Skill、往返次数、命中率与实际 Token 变化 |
| **P2** | 支持标准 `SKILL.md` 导入 | 兼容 [Agent Skills 开放规范](https://github.com/agentskills/agentskills) 的声明式元数据与分级参考结构 |
| **P2** | 用户自定义技能管理 | 提供本地启用/禁用、编辑、导入导出与冲突管理界面 |
| **P2** | 技能版本管理与安全审查 | 第三方 Skill 标记来源与版本，导入及更新时进行静态安全审查与风险提示 |

> **实施节奏建议**：优先落地 **P0 概念解耦**（将 `AiSkill` 业务入口、Policy 权限与 Agent Skills 拆分，几乎无额外延迟代价）；随后选取 2–3 个高权重长指引（如重范例视觉模块、研究规划指引、多工具远程 MCP 目录）在强/中/弱模型及支持/不支持 Prompt Cache 的接口上做真实 A/B 实测，根据首字耗时、加载命中率、修图触发率与总费用反推 `visual-*` 的最终切分粒度。

---

## 9. 安全边界与待验证项

### 9.1 不可突破的安全红线

- **第三方 Skill 视为不可信指令**：用户导入的第三方 `SKILL.md` 及附带资源一律按不可信文本处理，**禁止自动执行其中脚本、读取任意本地文件或获得系统/课表/外发权限**。
- **权限零扩张**：加载任何内置或自定义 Skill，均不得放宽 `AiCapabilityPolicy`、`MemoryPolicy`、`RepairPrivacy`、审批确认或隐私脱敏规则。
- **不破坏现有验证基线**：升级后的交付质量、隐私隔离、无工具模型兼容性，必须沿用并满足 [公开验收规范](ai-acceptance.md) 中的 P0 一票否决条款。

### 9.2 立项与验收前必须实测的问题

1. **真实成本与缓存权衡**：在支持与不支持 Prompt Cache 的多类供应商上实测总输入/输出 Token、首字耗时与整轮耗时，确认按需加载收益大于额外往返开销。
2. **加载准确率与误触发率**：统计简单问题不触发加载的比例、复杂任务准确加载对应 `visual-*` 模块的成功率，以及跨强/中/弱模型的工具调用稳定性。
3. **无 Function Calling 降级表现**：核验不支持工具调用的模型在兼容模式下仍能正常产出 `Guga Lang` 图解与回答。

---

## 10. 参考资料

详细规范对照、设计取舍与安全/许可说明见 [下一阶段参考规范与文献](ai-next-references.md)。主要文献如下：

- [Agent Skills 开放规范](https://github.com/agentskills/agentskills)
- [Claude Agent Skills 官方文档](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)
- [OpenAI Skills 官方文档](https://developers.openai.com/api/docs/guides/tools-skills)
- [OpenAI Tool Search](https://developers.openai.com/api/docs/guides/tools-tool-search)
