# 咕嘎 AI 2.0 实施计划：Skill、长期记忆、原生卡片

> 已归档，不具实施效力。当前依据见[文档索引](../README.md)。

> 历史方案。文中的分支、开发步骤和 5 项失败测试只描述起草时的基线。当前实现与待验收项见[文档索引](../README.md)。

写于 2026-12-13，交给接手的 AI 编程助手按阶段实现。每个阶段单独成一个分支和 PR，做完一个阶段、测试通过、作者确认后再开始下一个。

## 0. 开工前必读

| 项目 | 内容 |
|---|---|
| 仓库 | `https://github.com/zhouwu97/guga-class`（本地 `E:\AI\guga`） |
| 主分支 | `main`；当前工作分支 `release/v1.0-baseline` |
| 规则 | 先读 [AGENTS.md](../../AGENTS.md)：提交只署作者本人，**不得出现任何 AI 名字或 `Co-Authored-By` 行**；只改任务需要的文件；未经同意不推送、不改历史 |
| 构建与测试 | 见 [README.md](../../README.md)。完整版加 `--dart-define=GUGA_EDITION=full`，不加是应用商店版 |
| 两个版本 | `lib/ai_endpoint.dart` 里 `aiBuiltinEnabled = fullEdition`。内置接口、Skill 执行、记忆只在完整版里编进去；应用商店版只有「外部 AI 导入」 |
| 设计稿 | `output/design/guga-ai-preview.html`，AI 页界面以它为准；稿子以外的新界面先给作者看方案再写代码 |
| 体积目标 | AI 相关增量：完整版 ≤ 800 KiB，应用商店版 ≤ 300 KiB，以 Release 构建实测为准。不引入大型原生依赖 |
| 现存失败测试 | `flutter test` 目前有 5 项失败，都在课表周视图（`packages/timetable/.../week_view.dart` 的 `_WeekLagState.dispose`）和课表页的周期计时器上，和 AI 无关。不要把它们算成你引入的问题，也不要顺手去改 |

### 现有 AI 代码（`lib/features/ai/`）

| 文件 | 作用 |
|---|---|
| `assistant.dart` | 对话主页面（约 1700 行），`part 'panels.dart'` |
| `panels.dart` | 侧栏、「···」菜单、配置面板、上下文面板、选模型 |
| `agent.dart` | 多轮工具调用调度；已经按 `AiSkill` 选提示词和工具 |
| `skills.dart` | **已有 8 个内置 Skill 的枚举**（free、scan、adjust、agenda、freeTime、exams、study 等），含 `fromMessage` / `route` 自动匹配和 `permits` 权限检查。**尚未提交，也没有界面入口** |
| `tools.dart` | 本地工具：`get_schedule`、`get_exams`、`find_free_time`、`check_conflicts`、`get_statistics`；`toolsFor(skill)` 按 Skill 过滤 |
| `session.dart` | 会话存储（每个课表各自一组会话） |
| `answer.dart` | Markdown 与 HTML 预览渲染 |
| `model_picker.dart` | 思考强度卡片、`shortModel`、`groupModels` |
| `glass.dart` | AI 页专用玻璃组件 `AiGlass`、菜单 `showAiMenu`、加载扫光 `AiShimmerLabel` |
| `mascot.dart` | 输入框上的像素小人「小咕嘎」 |

API Key 和接口配置在 `lib/ai_settings.dart`（`AiProfiles`），存在系统安全存储里。

## 1. 总原则

- 不建服务器、不要账号、不跑本地大模型、不开后台常驻服务。
- 用户自己填 API。没打开 AI 页时不发任何 AI 网络请求。
- **模型只提议，本地代码执行**：所有改课表的动作都要先给用户看确认卡片，用户点了才写入，而且能撤销。工具权限由 Skill 在本地强制限制，模型不能自己扩大。
- 课表、考试一律实时查询，不写进长期记忆。
- 记忆默认只存在本机，不进课表备份。
- 新代码拆成独立文件，不要继续往 `assistant.dart` 里堆。

## 2. 第一阶段：Skill 系统接上界面（分支 `feat/ai-skills`）

`skills.dart` 和 `agent.dart` 里的路由已经有了，这一阶段把它做完整，并给出界面入口。

1. **整理 `skills.dart`**：每个 Skill 补上图标、一句话说明、`maxSteps`（默认 5）、是否需要确认。工具白名单继续由 `allowed` 控制，`agent.dart` 执行工具前必须用 `permits` / `allowed` 再检查一遍。
2. **自动匹配**：保留本地规则匹配（`route`），不为匹配额外调用一次模型。匹配不到就走 `free`。
3. **界面入口**（先按下面的方案给作者看效果图，确认后再写）：
   - 空态的建议列表改成从 Skill 生成，点一下进入对应 Skill 并预填示例。
   - 输入框「＋」面板里，相机、照片、文件三格下面加一行「技能」，弹出全部 Skill 的半屏面板。
   - 当前对话进入某个 Skill 时，输入框上方显示一个小胶囊「识别课表 ×」，点 × 回到自由对话。
4. **执行过程展示**：回复顶部的「已完成 · 2 次查询」展开后，写明这一轮用了哪个 Skill。
5. **测试**：
   - 每个 Skill 的路由规则写单元测试（典型输入 → 预期 Skill）。
   - 越权测试：只读 Skill 收到模型给出的修改提案时必须拒绝。
   - 工具参数异常（空参数、坏 JSON、未知工具）不能让整轮对话失败，要把错误回传给模型重试一次，再不行就提示用户。

验收：8 个 Skill 都能从界面进入，也能自动匹配到；只读 Skill 不会产生写入；`flutter analyze` 没有新问题；新增测试通过。

## 3. 第二阶段：轻量长期记忆（分支 `feat/ai-memory`）

新建目录 `lib/features/ai/memory/`。

### 数据

```text
ApplicationSupportDirectory/ai_memory/memories.json
```

每条记忆的字段：`id`、`category`（profile 个人信息 / preference 学习偏好 / routine 作息 / goal 目标 / task 临时任务）、`text`、`source`（manual 或 auto，以及来源会话 id）、`created`、`updated`、`expires`（临时任务才有）、`pinned`。

文件建议用存在安全存储里的密钥加密。不进课表备份和导出。

### 写入记忆

1. **手动**：用户说「记住……」「以后……」时，模型输出一个 `memory` 提案，界面显示「已记住：……　编辑　撤销」卡片。
2. **自动**（设置里的开关，默认关）：让模型在正常回答里顺带输出 `memory_candidates`，不额外请求接口。由本地代码判断是否重复、是否和旧记忆矛盾、是否属于禁存内容，再决定存不存。
3. **禁存内容**：密码、API Key、学号、身份证号、手机号、具体住址。用正则在本地过滤，命中的直接丢掉。

### 读取记忆

- 每轮最多召回 8 条，总共不超过约 500 Token。先按当前 Skill 需要的类别筛，再按关键词重合度和更新时间排序。
- 召回的记忆放在系统提示里单独一段，标明「用户的长期偏好，可能过时」。
- 回复的「已完成」行里显示「引用了 3 条记忆」，点开能看到是哪几条。

### 整理

存记忆时合并完全相同或高度相似的条目；用户明确纠正时直接更新旧记忆；过期的临时任务自动失效。不在后台定时调用 AI。

### 界面（先给方案）

- 侧栏加「记忆」入口：记忆列表按类别分组，每条都能编辑、删除，左滑删除并给 5 秒撤销（和 App 其他列表一致）。
- 「···」菜单加「临时对话」：不读记忆、不写记忆、不保存记录。
- 设置里加「自动记忆」开关，附一句隐私说明。

### 测试

去重、矛盾更新、过期失效、禁存过滤、召回条数和 Token 上限、临时对话不落盘、应用商店版不包含记忆代码。

## 4. 第三阶段：原生卡片，即生成式 UI（分支 `feat/ai-cards`）

新建 `lib/features/ai/components/`。

- 模型在回复里输出一个 fenced 代码块，语言标记为 `guga-card`，内容是 JSON：`{"type": "...", "data": {...}}`。
- `renderer.dart` 负责解析，按 `type` 分发；解析失败时退回 Markdown 原样显示，不能让整条消息出错。
- 卡片里的时间和冲突一律由本地工具重新计算，不直接信模型给的数字。

首批卡片（样式照设计稿里的 `.deliv` / `.chg` / `.inline` 卡片）：

| type | 内容 | 可做的操作 |
|---|---|---|
| `free_time` | 空闲时段列表 | 点某段加入复习计划 |
| `exam_countdown` | 考试倒计时 | 跳到考试详情 |
| `schedule` | 某天的课程时间轴 | 跳到课表 |
| `study_plan` | 复习计划（时间段 + 科目） | 勾选完成、保存、重新安排 |
| `checklist` | 任务清单 | 勾选，状态存本地 |
| `chart` | 柱状图或环形图（课时统计） | 无 |

已有的变动确认卡（`ChangeCard`）和 HTML 预览保留不动。

测试：每种卡片的解析（正常输入、缺字段、坏 JSON 退回 Markdown），以及勾选状态能持久化。

## 5. 每个阶段完成时都要做

1. `flutter analyze` 没有新问题；`flutter test` 除上面说的 5 项旧失败外全部通过。
2. 分别构建完整版和应用商店版的 Release APK，记录体积增量，写进 PR 描述。
3. 在模拟器上截图（浅色、深色各一张），附在 PR 里。
4. 更新 README 和 `docs/technical-notes.md` 里与隐私和数据发送范围有关的说明。
5. 提交信息用中文，格式照仓库已有的「咕嘎课程表：……」，遵守 AGENTS.md 的署名规则。
