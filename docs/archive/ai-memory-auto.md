# 自动记忆方案

> 已归档，不具实施效力。当前依据见[文档索引](../README.md)。

状态：**历史设计稿（方案已修订并并入主计划）**。原稿拟议的“四类画像无条件常驻注入”和写入通道已升级为分层记忆体系与双通道统一设计，实施请以 [AI 4.1 统一智能架构与质量重构计划](../ai-4.1-plan.md)（M3）为唯一依据，待 M0 迁入 `docs/archive/`。证据、删除边界和加密存储沿用[长期记忆的证据与遗忘](ai-memory-lifecycle.md)，本文不重复。

## 目标

用户自然聊天时说过的稳定信息会被自动记住，以后讲题、复习和安排时间时直接用上，用户不用自己添加或重复介绍。手动添加只用于补充和纠错。用户能看到每次记住了什么，随时可以撤销。

例：用户说过“我是大一学生，数学基础比较差，喜欢先看例子再听原理”。几天后新开对话问“什么是特征值”，回答应从具体例子讲起。

## 参考做法

| 来源 | 写入 | 使用 |
|---|---|---|
| [ChatGPT](https://help.openai.com/en/articles/8590148-memory-in-chatgpt) | 模型在回答中主动保存，[一项对 2050 条记忆的研究](https://arxiv.org/abs/2602.01450)发现 96% 由系统发起 | 已存记忆每轮整体带上；“参考聊天记录”独立开关 |
| [Gemini](https://support.google.com/gemini/answer/16598469?hl=en-GB) | 用户要求保存的信息与从过去对话归纳的记忆分开 | 删除来源聊天后才能让它忘掉 |
| [Claude](https://support.claude.com/en/articles/11817273-use-claude-s-chat-search-and-memory-to-build-on-previous-context) | 聊天时按主题保存，后台只合并整理，不新增事实 | 过去聊天按需检索；项目记忆相互隔离 |
| [LibreChat](https://www.librechat.ai/docs/features/memory) | 显式保存用工具；后台代理可选 | 全部条目每次带上，有总量上限 |
| [Mem0](https://github.com/mem0ai/mem0/blob/main/mem0/configs/prompts.py) | 先提取事实，再与旧记忆比对，决定新增、更新、删除或不动 | 按相关性检索 |
| [Vertex AI Memory Bank](https://docs.cloud.google.com/agent-builder/agent-engine/memory-bank/generate-memories) | 提取与合并分两步，同一范围内合并，保留修订 | 按范围读取 |

ChatGPT 每轮注入的具体内容未公开，相关描述来自[外部逆向分析](https://manthanguptaa.in/posts/chatgpt_memory)，只作参考。

咕嘎借鉴其交互，保留本机原话证据核验：只记用户亲口说过的事实，不推断性格、心理和身份。用户自带服务商，所以跨会话引用比 ChatGPT 更保守。

## 现状与缺口

| 能力 | 现状 | 位置 |
|---|---|---|
| 回答末尾附记忆候选 | 已有，流式时隐藏；默认关闭 | [memory_protocol.dart](../../lib/features/ai/memory/memory_protocol.dart) `memoryProtocolPrompt` |
| 证据核验、去重、纠正、删除边界 | 已有 | [memory_filter.dart](../../lib/features/ai/memory/memory_filter.dart)、[memory_store.dart](../../lib/features/ai/memory/memory_store.dart) |
| 按版本撤销 | 已有 | `MemoryStore.undoChange` |
| 用户记忆召回 | 未置顶的条目必须与问题有字面重合；固定 `requireRelevanceForUnpinnedUser: true` | [memory_recall.dart](../../lib/features/ai/memory/memory_recall.dart)、[turn_answer.dart](../../lib/features/ai/turn_answer.dart) `_recall` |
| 技能类别过滤 | 部分技能会滤掉个人背景和长期目标 | `memoryCategoriesFor` |
| 讲解对话 | 不读记忆，也不写记忆 | [turn_decision.dart](../../lib/features/ai/turn_decision.dart) 的 `memory` 判断；`_remember` 在 `decision.teaching` 时直接返回 |
| 带记忆的副作用 | 本轮有召回即视为私有输入，关闭图解修复、讲解修订和连续讲解衔接 | `turn_answer.dart` 的 `privateInput`、[agent_reply.dart](../../lib/features/ai/agent_reply.dart) `finalize` |
| 自动写入提示 | 只有手动写入进入 `saved`；工具路径只回传条数 | `_remember`、[memory_tools.dart](../../lib/features/ai/memory/memory_tools.dart) `onMemorySaved` |
| 工具路径证据不足 | 非显式请求未过证据核验时弹确认 | [memory_service.dart](../../lib/features/ai/memory/memory_service.dart) |
| 默认值与存储 | 自动记忆、周期整理默认关闭；关闭时不写入偏好文件，无法区分“关过”和“没动过” | [assistant.dart](../../lib/features/ai/assistant.dart)、[panels.dart](../../lib/features/ai/panels.dart) `savePrefs` |
| 周期整理 | 只看当前会话，本轮结束前等待完成 | [periodic_review.dart](../../lib/features/ai/memory/periodic_review.dart)、`turn_answer.dart` `finish` |
| 参考聊天记录 | 没有 | — |

## 拟定决定

1. **写入通道**　普通对话的自动记忆继续用回答末尾的 `memory_candidates`，不增加请求。记忆工具只用于用户明确要求记住、修改或忘掉，以及查旧记忆。用户自带接口时，工具调用会多一轮完整请求并重复计费。
2. **默认值**　新安装默认开启自动记忆。老用户保持原状，首次进入 AI 页显示一次说明卡片，由用户决定是否开启。偏好文件需要新增标记，区分新安装与升级。周期整理保持独立开关，默认关闭。
3. **提示与撤销**　自动记住后，在对应消息下方显示一行“已记住 · 内容 · 撤销”；更新已有条目时显示“已更新记忆”。只在写入成功后显示，撤销走 `undoChange` 的版本校验。手动记住的卡片保持不变。
4. **讲解对话**　讲解时也读取稳定画像，也接收自动候选。只带稳定画像不算私有输入，图解修复与连续讲解照常进行。本轮新写入记忆，或带入了任务、事件等情景记忆时，仍按私有输入处理。
5. **常驻画像**　个人背景、偏好、作息、目标四类用户记忆不按关键词筛选，绕过技能类别过滤，按“置顶优先、再按创建时间”的固定顺序放入独立预算，便于服务商缓存。超出预算时在记忆页和保存提示中说明，不静默截断。任务、事件、主题、项目仍按相关性检索，课表与考试实时查询。

以下限制不变：作用域、服务商授权、临时对话、角色场景、用户拒绝使用记忆、锁定条目、凭据与敏感信息过滤。

## 写入规则

- 自动候选未通过原话证据核验时静默丢弃，不弹确认。
- 自动写入可以更新同一场景下未锁定的同一条目，不能覆盖锁定条目，不能删除已有记忆。删除和批量修改仍需确认。
- 一句话可拆成多条带条件的事实，例如“竞赛题用拼音变量名”和“实验报告用英文”，不能扩大为“所有代码”。
- “这周”“明年”等相对时间按发言时间核对，短期内容带有效期。

## 后续阶段

**参考聊天记录**　独立开关，默认关闭。只取同一工作区、同一已授权服务商的最近 8 至 15 次对话，按相关性和时间挑选用户原话片段，初始预算 500 至 1500 tokens，按实测调整。排除临时对话、角色场景、附件、网页来源、敏感内容和标记为不参与整理的消息。早于删除边界 `reviewAfter` 的消息不能带入，避免刚忘掉的内容从聊天记录回来。用户能看到本轮参考了哪些聊天。

**周期整理异步化**　回复结束后在前台空闲时执行，不阻塞本轮。切换工作区或服务商、清空记忆、退到后台时取消；写入前按 `reviewAfter` 和条目版本复核。一次请求完成“相关旧记忆 + 新原话 → 新增或修改提案”，由本地核验决定是否写入。只合并和纠正自动产生的条目；手动、锁定和显式保存的条目只读，不删除。

## 验收

- **离线回归**　用模拟回复覆盖：中文否定、条件偏好、临时状态、第三方陈述、前后纠正、锁定条目、删除后不复现、讲解对话的读写、常驻画像顺序与预算、只读画像不影响图解修复、撤销后版本冲突。
- **实测**　第 2 步完成后，用 20 至 30 条没给模型看过的中文短对话，在至少三家服务商上测试：误记率、漏记率、跨会话是否用上、额外请求数。先看误记率，再看命中率。

| 优先级 | 内容 |
|---|---|
| P0 | 常驻画像与讲解对话打通；自动记忆默认值、保存提示与撤销；对应离线回归 |
| P1 | 小样本实测并调整提示词；周期整理异步化；参考聊天记录 |
| P2 | 多模型盲测、容量管理与整理质量 |

## 不做

- 不接入向量数据库或第三方记忆服务，不重写加密存储。
- 不让模型直接删除记忆，不把模型自报的置信度当作证据。
- 不从网页、附件、卡片或第三方陈述中自动提取记忆。
