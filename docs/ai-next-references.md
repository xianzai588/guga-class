# 咕嘎下一阶段参考规范与文献（Agent Skills & Dynamic Context）

> 核对日期：2026-12-17  
> 对应计划：[Guga Agent Skills & Dynamic Context Engine 1.0](ai-next-plan.md) · [文档索引](README.md)

本文保留咕嘎下一阶段「按需加载提示词（Progressive Disclosure）与动态上下文引擎」规划所参考的公开规范、官方文档与源码对照锚点，用于后续架构评审、协议兼容核对与安全边界复查。当前仍处于下一阶段规划状态，**尚未引入下列规范对应的外部 SDK、云端托管能力或自动化执行环境**。

---

## 1. 核心公开规范与官方文档

### 1.1 Agent Skills 开放规范

- 链接：[Agent Skills 开放规范（GitHub）](https://github.com/agentskills/agentskills)
- 核心内容：定义跨 Agent 复用的技能目录结构与 `SKILL.md` 格式，通过精简的元数据（名称、用途描述）做发现索引，正文承载详细指令，并在需要时引用附属参考资料，实现渐进式披露。
- 咕嘎借鉴与边界：
  - 用于 **P2 阶段**支持标准 `SKILL.md` 导入与用户自定义技能管理的格式对照。
  - 咕嘎移动端仅将导入的技能解析为受限指令与只读参考资料；**绝不自动执行技能包内的脚本，不授予任意文件读写、网络外发或课表修改权限**。后续如引入解析代码或参考片段，需在正式立项时核对上游最新 LICENSE。

### 1.2 Claude Agent Skills 官方文档

- 链接：[Claude Agent Skills Overview](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)
- 核心内容：系统阐述三级渐进式披露（Progressive Disclosure）架构——L1 常驻极简元数据目录、L2 按任务需求加载完整 Skill 说明、L3 按需读取更细的参考文件与工具细节，使单一 Agent 可扩展至大量专业能力而不必每轮塞入全量提示词。
- 咕嘎借鉴与边界：
  - 直接启发咕嘎将现有按上下文预算静态裁剪的 `HandbookLevel`（`full` / `reference` / `core`）演进为 L1 / L2 / L3 按任务需求动态加载，并将 `Guga Lang` 完整手册拆分为 `visual-core` 与五个可自由组合的视觉能力模块。
  - 仅借鉴架构分层思想，不绑定特定模型供应商的专属 Skills API 或托管运行环境。

### 1.3 OpenAI Skills 官方文档

- 链接：[OpenAI Skills Guide](https://developers.openai.com/api/docs/guides/tools-skills)
- 核心内容：介绍将特定领域指令、流程经验与参考资源封装为可按需启用的 Skills，并阐述 Skills 与常规工具调用、运行环境之间的协作关系。
- 咕嘎借鉴与边界：
  - 用于对照 `System Prompt`、`Skill`、`Tool`、`Memory`、`Resource` 与 `Policy` 的职责拆分，推动现有 `AiSkill` 业务路由与真正 Agent Skills 解耦。
  - 咕嘎保持本地 Dart `AgentRuntime` 单一执行循环与宿主权限中心，不将权限决策下放给 Skill 文本。

### 1.4 OpenAI Tool Search

- 链接：[OpenAI Tool Search Guide](https://developers.openai.com/api/docs/guides/tools-tool-search)
- 核心内容：提供工具定义延迟加载（Deferred Tool Loading）与按需搜索机制，让模型在运行期根据当前任务检索并加载所需工具 Schema，减少庞大工具清单对上下文与模型决策的干扰。
- 咕嘎借鉴与边界：
  - 启发咕嘎在 Dart 本地实现跨供应商兼容的 `discover_tools` 内部工具（搭配 `discover_skills`、`load_skill`、`read_skill_reference`），不要求接入特定供应商专有参数。
  - 工具发现严格限定在宿主当前轮次已授权工具集合内，不因工具被“发现”而绕过确认审批、隐私审查或能力策略；同时保留无 Function Calling 模型的降级兼容路径。

---

## 2. 关联历史文献

AI 4.0 / 4.1 阶段已完成的运行时、交付检查、生成式界面、记忆与 MCP 上游文献和许可证评估已归档保存，可与本文对照查阅：

- [AI 4.0 架构参考与许可证评估（已归档）](archive/ai-4-references.md)：涵盖 LangChain.dart、Anthropic *Building effective agents*、OpenAI Agents SDK、LangGraph、AG-UI、Vercel AI SDK、Thesys OpenUI、Open WebUI、RikkaHub、Mem0、Hindsight 与 MCP 协议对照。

其中 Anthropic 的 [Building effective agents](https://www.anthropic.com/research/building-effective-agents) 对「固定工作流 vs. 模型自主决策」「按需求递增复杂度」的区分，与下一阶段「保留模型直接回答的权利、不强行每轮先搜 Skill」的原则一脉相承。

---

## 3. 本轮规划核对的仓库源码锚点

以下为 2026-12-17 编写 [下一阶段计划](ai-next-plan.md) 时核对过的本地实现位置（对照 `main` `fda5769` 与 `ai42/visual` `b746efa`）：

| 领域 | 源码位置 | 核对结论 |
|---|---|---|
| 分层图解手册 | [handbook.dart](../lib/features/ai/generative_ui/lang/handbook.dart) | 已存在 `HandbookLevel { full, reference, core }`；`ai42/visual` 分支源码约 7.8K 字符，仍是单份完整手册按档裁剪。 |
| 提示词组装与裁剪 | [agent.dart](../lib/features/ai/agent.dart) | 默认使用 `HandbookLevel.full.compose(dynamicLayer)`，仅在上下文窗口不足时降级为 `reference` / `core`。 |
| 工具循环运行时 | [agent_runtime.dart](../lib/features/ai/agent_runtime.dart) | 现有统一工具循环，可直接承载 `discover_skills`、`load_skill`、`read_skill_reference`、`discover_tools` 本地兼容层。 |
| 现有业务技能路由 | [skills.dart](../lib/features/ai/skills.dart) | `AiSkill` 通过 `route` / `_match` 做用户输入关键词匹配，并耦合了 `prompt`、`allowed`、`maxSteps`、`needsConfirm` 与 `permits`。 |
| 能力与记忆权限边界 | [capabilities.dart](../lib/features/ai/security/capabilities.dart)、[memory_policy.dart](../lib/features/ai/security/memory_policy.dart)、[repair_privacy.dart](../lib/features/ai/security/repair_privacy.dart) | 宿主强管控安全边界，下一阶段任何 Skill 与动态工具加载均不得突破。 |
| 分层记忆与聊天证据 | [memory_recall.dart](../lib/features/ai/memory/memory_recall.dart)、[chat_evidence.dart](../lib/features/ai/memory/chat_evidence.dart) | 已具备四层记忆基础，下一阶段扩展模型按需检索能力与统一权限复用。 |
