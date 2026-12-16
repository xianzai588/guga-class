# 咕嘎课程表文档索引

使用和构建请看[项目首页](../README.md)。这里按维护任务列出入口。带版本号的验收记录保留当时的构建和样本，当前工作区的复核结果单列在下方。

## 维护入口

| 要做什么 | 从哪里看 |
|---|---|
| 查下一阶段唯一实施计划与统一架构路线 | [AI 4.1 统一智能架构与质量重构计划](ai-4.1-plan.md)（**唯一有效实施依据**，M0–M4 取代旧版计划） |
| 查存储、学校登录、文件导入、AI 识别和记忆权限 | [技术说明](technical-notes.md) |
| 了解 4.0 运行生命周期、预算与断点恢复 | [咕嘎 4.0 运行说明](ai-4-runtime.md)，依赖评估见[上游参考](ai-4-references.md) |
| 了解多轮工具调用、联网权限、来源与过程面板 | [咕嘎 Agent 运行时](ai-agent-runtime.md) |
| 查聊天附件与本地文档工具的边界和格式 | [附件与文档工具](ai-file-tools.md) |
| 查远程 MCP 工具配置、审批与安全边界 | [远程 MCP 工具](ai-mcp.md) |
| 核对正式聊天入口、发布范围与证据 | [AI 4.1 公开验收规范](ai-acceptance.md)（取代已归档的 [Runtime 1.0 旧规范](archive/ai-agent-acceptance.md)） |
| 查生成式 UI V2 设计、已知缺陷与收尾项 | [生成式 UI 2.0 方案](guga-ui-language-plan.md)与[guga v2 已知缺陷](guga-ui-v2-defects.md) |
| 选择可视化组件，核对颜色与文案 | [可视化回答总标准](ai-visual-standard.md) |
| 改协议、渲染、交互或失败处理 | [智能回答界面规范](guga-intelligent-ui-specification.md)第 5–8 节。第 9 节列实施状态，第 10 节列验收方法 |
| 逐项验收教学卡片和本机课表 | [P1 验收清单](guga-ui-p1-acceptance.md)和[分项结果、截图与设备记录](guga-ui-p1-results.md)，按 A–E 编号查找 |
| 验证对话中的图解、接口首段耗时和设置入口 | [互动图解与流式回复验收](ai-interactive-replies.md)，区分本机演示、模型生成、模拟器和 iOS 复核 |
| 改自动记忆的写入、常驻画像、保存提示或参考聊天记录 | [自动记忆方案](ai-memory-auto.md)，证据与删除规则见[长期记忆的证据与遗忘](ai-memory-lifecycle.md) |
| 查新旧解析器、历史回答和本地模型抽样 | [生成式界面与记忆复核](ai-ui-memory-replay.md)，含模拟器读屏操作、修复次数和跨会话检索 |
| 打包、签名、验证或发布学校资源 | [适配更新维护说明](adapter-updates.md) |
| 调整首页公告和远程提示 | [公告维护说明](notice.md) |

## 当前工作区复核 · 2026-12-14

### 已实现并有离线验证

| 范围 | 本轮确认的行为 | 可复查的用例 |
|---|---|---|
| 逐步讲解 | 过程演示要求步进器，参数探索可用滑块。代码行号能随步骤前进、回退，越界被拒绝，旧整数高亮可回放 | [讲解组件](../test/ai_teaching_components_test.dart)、[回答修复](../test/ai_visual_answer_test.dart) |
| 播放与辅助操作 | 切后台、滚出视口或手动调节时暂停。键盘、读屏增减和减少动态效果有组件测试 | [讲解组件](../test/ai_teaching_components_test.dart)、[P1 分项测试](../test/ai_teaching_p1.dart) |
| 本机考试 | 显示实际重叠时段与另一科名称。首尾相接无冲突，普通考试和整天的密度条不标红，地点为空时显示“地点未录入” | [本机视图](../lib/features/ai/generative_ui/local_views.dart)、[P1 分项测试](../test/ai_teaching_p1.dart) |
| 矩阵与图 | 网格路径计数和广度优先遍历均有示例。已测三档宽度、三档字号与浅深色共 18 种布局组合，以及状态联动、非法输入回滚与长标签换行 | [内置示例](../lib/features/ai/generative_ui/examples.dart)、[矩阵与图测试](../test/ai_teaching_components_test.dart)、[追问与层级图](../test/ai_inline_reply_test.dart) |
| 联网与备赛计划 | 模拟检索响应，验证检索词确认、跨轮来源编号、课表查询、调整、冲突检查、取消和确认保存 | [运行时测试](../test/ai_agent_runtime_test.dart)、[真实聊天入口](../test/ai_lesson_test.dart)、[预览测试](../test/ai_plan_preview_test.dart) |
| 记忆核验 | “晚上 11 点半前”能和“23:30 前”对应，前后颠倒会被拒绝。“明年”只在知道发言时间时核对具体年份。错误年级、专业和年份均拒绝 | [原文核验](../lib/features/ai/memory/memory_protocol.dart)、[自然对话回归](../test/ai_memory_review_test.dart) |
| 偏好纠正 | 同一场景下将刷题语言由 C++ 改为 Python，沿用原条目并保留修订历史。数据分析偏好独立保存。锁定和作用域限制继续生效 | [记忆合并](../lib/features/ai/memory/memory_filter.dart)、[跨会话回归](../test/ai_memory_review_test.dart) |

### 早期开发回归的验证范围

以下数字来自本轮接入期间的工作区记录。冻结版本的测试和制品哈希随提交另行交付，独立验收仍待执行。

| 检查 | 结果 |
|---|---|
| 完整版全量 | 349 项通过，0 项失败 |
| 商店版全量 | 343 项通过，2 项仅完整版适用的测试跳过，0 项失败 |
| 界面、对话和记忆专项 | 已计入全量测试。文件范围见[复查命令](ai-interactive-replies.md#复查命令) |
| 课表独立包 | 在 `packages/timetable` 运行测试，31 项通过 |
| 应用、测试及本地包静态分析 | `dart analyze lib test packages/timetable` 与 `flutter analyze --no-pub lib test packages` 均无问题 |
| 整个工作区静态分析 | `flutter analyze --no-pub` 通过。分析范围排除 Git 已忽略的 `build/` 和 `output/`，其中包含旧版验收脚本和源码快照 |

从仓库根目录复查源代码和两个版本的测试。

```powershell
dart analyze lib test packages/timetable
flutter test --no-pub --dart-define=GUGA_EDITION=full --reporter expanded
flutter test --no-pub --reporter expanded
```

另做了[固定回答回放和本地模型抽样](ai-ui-memory-replay.md)，未计入全量测试。3.0.2 的 100 份界面回答中，首轮可用 61 份，回放后可用 66 份，公式核算正确 55 份。旧版请求修复 39 次，工作区修正前 91 次，修正后 45 次。20 份普通对话均未出卡。另一组 24 条记忆样本中正例接受 12/12，反例拒绝 12/12。

### 仍待验收

- **界面与无障碍**　[P1 验收结果](guga-ui-p1-results.md)已记录 18 组布局、灰阶抽查和小米真机上的 TalkBack 键盘流程。模拟器已验证触摸探索与双击激活。真机触摸探索及实际播报仍待人工复核。
- **兼容与模型评测**　旧解析器能读取 17 份当前示例中的 9 份，尚未运行旧安装包。需排查 11 份可显示但公式核算未通过的回答，并用同一批题实测新旧请求的生成与修复效果。
- **自然对话记忆**　用 3.0.3 原始回复回放，6 条正例均能入库并跨会话检索，纠正后无重复。两个本地模型各实测一轮，分别仅写入 2/6、0/6。仍需按[自然对话对照方法](technical-notes.md#自然对话记忆对照方法)多轮验证提取、纠正与主动召回。

## 版本记录与历史方案

| 记录 | 可用于追溯的内容 |
|---|---|
| [AI 3.0.4](ai-3.0.4-acceptance.md) | 2026-12-14 的模拟器与实网交互。包哈希、测试总数仅适用于所述构建 |
| [AI 3.0.3](ai-3.0.3-acceptance.md) | 三层校验、公式复算与小规模自然对话实测。第 5 节保留原始漏存结果 |
| [AI 3.0.2](ai-3.0.2-acceptance.md) | 四模型 120 份样本的首次评测与兼容性基线 |
| [AI 3.0.1](ai-3.0.1-acceptance.md) | 早期修复、两版构建对照与审计 |
| [AI 2.0 实施计划](ai-2.0-plan.md) | 技能、长期记忆和原生卡片的最初设计。分支安排和当时的 5 项失败测试已过时 |
| [适配更新方案](adapter-update-plan.md)与[初验记录](adapter-update-validation.md) | 2026-12-06 至 12-07 的实现范围和复核。发布前另查维护说明中的签名、国内镜像和 iOS 条件 |

## 学校适配数据

[学校矩阵](school-matrix.md)与[校外可达性](school-reachability.md)记录 2026-12-04 的目录和网络环境。查单个入口可对照[可达性明细](school-reachability.tsv)和[脚本静态审计](adapter-audit.tsv)。网络探测、脚本启动和成功导入课表是三项独立的验证，历史结果不能保证当前可登录或可导入。
