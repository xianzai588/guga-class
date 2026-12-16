# 咕嘎智能回答界面 P1 验收结果

> 已归档，不具实施效力。当前依据见[文档索引](../README.md)。

2026-12-14 · Flutter 3.41.8 · Dart 3.11.5 · [验收计划](guga-ui-p1-acceptance.md) · [规范第 9 节](guga-intelligent-ui-specification.md#9现状差距与实施顺序) · 截图预览（历史本机路径 `output/p1/index.html`）

**A1–E6 共 25 项均有通过的自动化用例。P1 尚待人工读屏复核。** 在小米真机开启 TalkBack 后，已通过键盘完成逐步、播放、暂停、重播和退出。[模拟器补充复核](ai-ui-memory-replay.md)已验证触摸探索和双击激活。尚未在真机上用手指完成该流程，也未人工听辨语音。

## 运行记录

| 检查 | 通过 | 失败 | 完整输出 |
|---|---:|---:|---|
| 计划指定的三个文件 | 107 | 0 | 指定测试（历史本机路径 `output/p1/targeted.txt`） |
| 默认版全量 | 268 | 0 | 默认版（历史本机路径 `output/p1/full.txt`） |
| 完整版全量 | 273 | 0 | 完整版（历史本机路径 `output/p1/edition-full.txt`） |
| G04、G05 截图脚本 | 18 | 0 | 布局检查（历史本机路径 `output/p1/renders.txt`） |
| 静态分析 | 无问题 | 0 | dart analyze lib test（历史本机路径 `output/p1/analyze.txt`） |

本轮可直接归属的**新增测试共 25 项**，含 [22 项分项用例](../../test/ai_teaching_p1.dart)、[2 个新增示例回归](../../test/ai_teaching_components_test.dart)（二分未命中、一般二次函数）和 [1 项补图标记回归](../../test/ai_visual_answer_test.dart)。一个测试可覆盖多个验收编号，同一编号也可由多个测试交叉核对。默认版全量较计划的 218 项增加 50 项，含工作区其他功能的新增测试。两个发行版、指定测试、截图测试的数字不相加。

从仓库根目录运行。曾因本机虚拟内存不足中断全量测试，复跑把全量并发限制为 2，测试范围不变。

```powershell
flutter test --no-pub test/ai_generative_ui_test.dart test/ai_teaching_components_test.dart test/ai_visual_answer_test.dart --reporter expanded
flutter test --concurrency=2 --reporter expanded
flutter test --no-pub --dart-define=GUGA_EDITION=full --concurrency=2 --reporter expanded
dart analyze lib test
flutter test --no-pub output/p1/render_test.dart --reporter expanded
```

静态分析的完整输出为

```text
Analyzing lib, test...
No issues found!
```

## 自动化逐项对应

下表每一项均已通过，链接指向用例定义。分项文件通过 `part` 由教学组件测试载入。C6 只评价可测试的语义树、操作与焦点。

| 编号 | 核对内容 | 测试名称 |
|---|---|---|
| A1 | 五角色两套色值 | [A1 五种数据角色的浅深色线条和文字逐值匹配](../../test/ai_teaching_p1.dart#L29) |
| A2 | 白底和深色卡底，数据文字 ≥ 4.5∶1，线与点 ≥ 3∶1 | [A2 卡片底上文字对比度至少 4.5，图形至少 3](../../test/ai_teaching_p1.dart#L38) |
| A3 | 数值 9、11、13 与下标 4、5、6 的蓝、橙、紫联动 | [A3 第二步格框、指针、指标与公式字符共享颜色角色](../../test/ai_teaching_p1.dart#L63) |
| A4 | 重合时仅命中格为绿，mid 在上，L = R 在下 | [A4 命中仅最后一格为绿，合并指针上下分离](../../test/ai_teaching_p1.dart#L103) |
| A5 | 基础模式能力分流和旧消息回放 | [A5 基础提示快照和修复请求只声明兼容能力](../../test/ai_teaching_p1.dart#L156)<br>[A5 旧版标题和整数高亮回放不重试](../../test/ai_teaching_p1.dart#L235) |
| B1 | 过程演示与参数探索分流 | [B1 过程题需要步进器，函数几何及图表探索可只用滑块](../../test/ai_teaching_p1.dart#L267) |
| B2 | 正反向高亮、整数兼容及中间帧拦截 | [B2 中间帧越界高亮在播放前拦下](../../test/ai_teaching_p1.dart#L296)<br>[代码高亮按状态动态切换并拒绝越界状态](../../test/ai_teaching_components_test.dart#L597)<br>[步进器联动代码与公式，末步返回后高亮恢复](../../test/ai_teaching_components_test.dart#L640)<br>[代码高亮拒绝未知引用、越界和非整数，状态提交失败时回滚](../../test/ai_teaching_components_test.dart#L615)<br>[A5 旧版标题和整数高亮回放不重试](../../test/ai_teaching_p1.dart#L235) |
| B3 | 一次预算，拒绝退化和非复制动作 | [B3 降级、问题增多和非复制按钮不替换，升级和修复共享一次请求](../../test/ai_teaching_p1.dart#L311)<br>[升级结果更好时采用，且只请求一次](../../test/ai_teaching_components_test.dart#L971) |
| B4 | 首帧不播放，禁用首尾越界操作，支持重播 | [B4 首帧静止、首尾禁用和重新演示](../../test/ai_teaching_p1.dart#L368) |
| C1 | 点击、拖动后等待 2 秒 | [C1 播放中回退或拖动轨道均停止计时](../../test/ai_teaching_p1.dart#L395)<br>[播放时手动步进、触摸轨道、离开前台和销毁都会停止计时](../../test/ai_teaching_components_test.dart#L426) |
| C2 | inactive 与 paused 后不恢复播放 | [播放时手动步进、触摸轨道、离开前台和销毁都会停止计时](../../test/ai_teaching_components_test.dart#L426) |
| C3 | 滚出局部视口暂停 | [步进器在屏幕内滚出局部视口后暂停，滚回不会自动恢复](../../test/ai_teaching_components_test.dart#L522) |
| C4 | 播放时销毁后不再计时，无异常 | [播放时手动步进、触摸轨道、离开前台和销毁都会停止计时](../../test/ai_teaching_components_test.dart#L426) |
| C5 | Tab、方向键和焦点保持 | [C5 C6 Tab 从轨道到下一步和播放，语义焦点与键盘同步](../../test/ai_teaching_p1.dart#L412)<br>[方向键和读屏增减保持焦点，减少动态效果时格子和区间同步更新](../../test/ai_teaching_components_test.dart#L468) |
| C6 | 整步语义、当前值、按钮名称、增减与说明联动 | [C5 C6 Tab 从轨道到下一步和播放，语义焦点与键盘同步](../../test/ai_teaching_p1.dart#L412)<br>[C6 数组仅提供一段合并的读屏描述](../../test/ai_teaching_p1.dart#L433)<br>[C6 读屏摘要只跟随本步关联的解释，其他参数变化时同步更新](../../test/ai_teaching_p1.dart#L444)<br>[方向键和读屏增减保持焦点，减少动态效果时格子和区间同步更新](../../test/ai_teaching_components_test.dart#L468) |
| C7 | 手动可用，两类过渡时长为零 | [方向键和读屏增减保持焦点，减少动态效果时格子和区间同步更新](../../test/ai_teaching_components_test.dart#L468) |
| D1 | 允许 −1 隐藏，拒绝其他非法指针 | [D1 仅指针可以用 −1 隐藏，其余非法下标拒绝](../../test/ai_teaching_p1.dart#L464) |
| D2 | 比较三次，第四帧 L = 6、R = 5，未找到 | [D2 D3 找 12 逐帧清空并回退复原](../../test/ai_teaching_p1.dart#L482) |
| D3 | 回退后区间和配色复原 | [D2 D3 找 12 逐帧清空并回退复原](../../test/ai_teaching_p1.dart#L482) |
| E1 | 固定范围下三种图像及文字、语义 | [E1 同一坐标范围下的抛物线、水平线和无实根分支](../../test/ai_teaching_p1.dart#L527)<br>[E1 拖动后屏幕与读屏都不残留失效坐标](../../test/ai_teaching_p1.dart#L557) |
| E2 | 1/x 在 0 附近断开 | [1/x 在 0 附近断线、自动纵轴不被渐近线压扁](../../test/ai_teaching_components_test.dart#L1127) |
| E3 | 零边、共线与非垂直，保留可读原因 | [E3 零边、三点共线和非直角不画直角符号且解释原因](../../test/ai_teaching_p1.dart#L587) |
| E4 | 冲突时段、普通考试和密度柱的颜色 | [E4 考试行、日期柱和周课表不标红，仅冲突区间用红色](../../test/ai_teaching_p1.dart#L613)<br>[考试时间线：按日期排序、识别同日时间重叠、统计间隔](../../test/ai_teaching_components_test.dart#L703) |
| E5 | 首尾相接和地点缺失 | [E5 同一天首尾相接的考试无冲突，地点缺失有占位](../../test/ai_teaching_p1.dart#L655) |
| E6 | 模拟调课取消后逐字段比较 | [E6 打开、取消调课预览并重开课表后逐字段不变](../../test/ai_teaching_p1.dart#L677) |

### 原有示例和旧消息

[内置示例组](../../test/ai_teaching_components_test.dart)按“示例名 + 严格解析、通过运行时校验并符合总标准”命名。爬楼梯、选数不相邻、二分查找、二次函数图像、勾股定理、考试时间线与周课表共六例全部严格解析，无降级节点，运行时校验通过，讲解质量问题数均为 0。二分未命中与一般二次函数也执行同样的断言。

A5 使用含 `icon`、`tag` 和整数 `highlight` 的历史格式回放。标题状态可见，高亮行不随步骤改变，额外模型调用为 0。基础生成、基础修复和讲解升级只提示开放的能力，不提示 `mid`、`metric.color`、隐藏指针或表达式高亮。

### 内置提示与自动出卡

[完整版本的对话入口](../../lib/features/ai/assistant.dart)选择生成能力，[提示词](https://github.com/zhouwu97/guga-class/blob/0482b7e4c123f2966a58692b141767126614ec02/lib/features/ai/generative_ui/prompt.dart)按问题和上下文预算加载[机器规则](https://github.com/zhouwu97/guga-class/blob/0482b7e4c123f2966a58692b141767126614ec02/lib/features/ai/generative_ui/standard.dart)。陌生主题可由模型在独立末行给出补图建议。[自动补图标记逐字符隐藏，只有独立末行触发陌生主题](../../test/ai_visual_answer_test.dart)覆盖流式前缀、中断残片、敏感信息、纯文字要求、信息不足和成功补图。标记在显示与保存前剥离。模型服务仍会收到适用的规则，界面隐藏不保证提示词保密。

[校验与修复](https://github.com/zhouwu97/guga-class/blob/0482b7e4c123f2966a58692b141767126614ec02/lib/features/ai/generative_ui/repair.dart)每轮至多一次额外请求。使用本机模拟模型返回，不需要账号或联网请求模型。只有结果通过结构、运行时和语义校验，且讲解问题严格减少、没有引入新问题或不允许的动作，才替换有效原卡。

## 视觉与设备证据

### Flutter 测试渲染

离线查看器（历史本机路径 `output/p1/index.html`）可逐张切换组件、宽度、字号和灰阶。点击卡片可查看完整长图。文件位于本机 `output/p1`，由 Git 忽略。渲染脚本（历史本机路径 `output/p1/render_test.dart`）加载微软雅黑（含画布默认文字）、KaTeX、Consolas 和 Material Icons，使用真实 Flutter 组件，以 2 倍像素密度导出。测试渲染的视口宽度为逻辑像素，预览可按屏幕缩放。

| 视口宽度 | 文字倍数 | 浅色 | 深色 |
|---|---:|---|---|
| 320 | 1.0× | 彩色（历史本机路径 `output/p1/render/light-320-1.0.png`） / 灰阶（历史本机路径 `output/p1/render/light-320-1.0-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-320-1.0.png`） / 灰阶（历史本机路径 `output/p1/render/dark-320-1.0-gray.png`） |
| 320 | 1.3× | 彩色（历史本机路径 `output/p1/render/light-320-1.3.png`） / 灰阶（历史本机路径 `output/p1/render/light-320-1.3-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-320-1.3.png`） / 灰阶（历史本机路径 `output/p1/render/dark-320-1.3-gray.png`） |
| 320 | 2.0× | 彩色（历史本机路径 `output/p1/render/light-320-2.0.png`） / 灰阶（历史本机路径 `output/p1/render/light-320-2.0-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-320-2.0.png`） / 灰阶（历史本机路径 `output/p1/render/dark-320-2.0-gray.png`） |
| 380 | 1.0× | 彩色（历史本机路径 `output/p1/render/light-380-1.0.png`） / 灰阶（历史本机路径 `output/p1/render/light-380-1.0-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-380-1.0.png`） / 灰阶（历史本机路径 `output/p1/render/dark-380-1.0-gray.png`） |
| 380 | 1.3× | 彩色（历史本机路径 `output/p1/render/light-380-1.3.png`） / 灰阶（历史本机路径 `output/p1/render/light-380-1.3-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-380-1.3.png`） / 灰阶（历史本机路径 `output/p1/render/dark-380-1.3-gray.png`） |
| 380 | 2.0× | 彩色（历史本机路径 `output/p1/render/light-380-2.0.png`） / 灰阶（历史本机路径 `output/p1/render/light-380-2.0-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-380-2.0.png`） / 灰阶（历史本机路径 `output/p1/render/dark-380-2.0-gray.png`） |
| 600 | 1.0× | 彩色（历史本机路径 `output/p1/render/light-600-1.0.png`） / 灰阶（历史本机路径 `output/p1/render/light-600-1.0-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-600-1.0.png`） / 灰阶（历史本机路径 `output/p1/render/dark-600-1.0-gray.png`） |
| 600 | 1.3× | 彩色（历史本机路径 `output/p1/render/light-600-1.3.png`） / 灰阶（历史本机路径 `output/p1/render/light-600-1.3-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-600-1.3.png`） / 灰阶（历史本机路径 `output/p1/render/dark-600-1.3-gray.png`） |
| 600 | 2.0× | 彩色（历史本机路径 `output/p1/render/light-600-2.0.png`） / 灰阶（历史本机路径 `output/p1/render/light-600-2.0-gray.png`） | 彩色（历史本机路径 `output/p1/render/dark-600-2.0.png`） / 灰阶（历史本机路径 `output/p1/render/dark-600-2.0-gray.png`） |

每种组合含 8 张卡片，分别展示二分第 2 步、命中、空区间、函数三种状态、考试时间线及长内容。最后一张包含长中文、负数、小数、16 格数组、长公式和代码。脚本核对卡片范围、控件及指针之间不重叠、无框架溢出或降级，只有数组与公式可局部横滚。

浏览器检查（历史本机路径 `output/p1/preview.txt`）验证了 36 张长图的 288 个卡片视图、21 张真机原图和预览页在 320、390、768、1100、1400 像素宽度下的布局。灰阶抽查中，L 与 R 由文字和下方位置区分，mid 位于格上方，虚线圈出区间。命中格保留“L = R”和结果句，冲突行保留时段及科目。实心顶点与空心零点有形状差异。抽查没有发现刻度方块或整条消息横向滚动。

### Android 真机

小米 23127PN0CC，Android 17，独立测试包 `app.guga.p1checks`，使用模拟课表（历史本机路径 `output/p1/demo.dart`）和独立入口（历史本机路径 `output/p1/device.dart`）。截图是设备画面。未安装或替换用户的正式应用。

| 操作 | 真机截图和记录 |
|---|---|
| 找 13 | 比较 7（历史本机路径 `output/p1/phone/search-1.png`） → 比较 11（历史本机路径 `output/p1/phone/search-2.png`） → 命中 13（历史本机路径 `output/p1/phone/search-3.png`） |
| 找 12 | 第 1 步（历史本机路径 `output/p1/phone/miss-1.png`） → 第 2 步（历史本机路径 `output/p1/phone/miss-2.png`） → 第 3 步（历史本机路径 `output/p1/phone/miss-3.png`） → 区间为空（历史本机路径 `output/p1/phone/miss-4.png`） → 回退（历史本机路径 `output/p1/phone/miss-back.png`） |
| 函数图像 | a = 1（历史本机路径 `output/p1/phone/plot-1.png`）、a = 0（历史本机路径 `output/p1/phone/plot-0.png`）、a = −0.5（历史本机路径 `output/p1/phone/plot-half.png`）、a = −1（历史本机路径 `output/p1/phone/plot-down.png`） |
| 考试时间线 | 模拟考试（历史本机路径 `output/p1/phone/exams.png`）中只有 10:00–11:00 的实际冲突行标红，普通考试和日期密度柱保持常规颜色 |
| TalkBack 焦点 | 轨道（历史本机路径 `output/p1/phone/read-track.png`） → 下一步（历史本机路径 `output/p1/phone/read-next.png`） → 第 2 步（历史本机路径 `output/p1/phone/read-step2.png`） → 播放（历史本机路径 `output/p1/phone/read-play.png`） |
| TalkBack 播放 | 暂停后等待 2 秒（历史本机路径 `output/p1/phone/read-paused.png`） → 继续到末步（历史本机路径 `output/p1/phone/read-end.png`） → 重新演示（历史本机路径 `output/p1/phone/read-replay.png`） → 再次到达末步（历史本机路径 `output/p1/phone/read-replay-end.png`） |
| 退出与还原 | TalkBack 开启、键盘流程与返回退出（历史本机路径 `output/p1/phone/tb-cycle.txt`） · 卸载和设置核对（历史本机路径 `output/p1/phone/cleanup.txt`） |

第 3 步与回退截图 SHA-256 均为 `58D5A02176E2CA9A2E7DFBAE4EF675D041237019AA671D39E18D44D0408D35ED`。读屏流程使用 ADB 发送 Tab、Enter 和返回键。系统 TalkBack 提示遮住了部分顶部标题，常规截图另列。测试结束后独立包已卸载，无障碍服务列表和总开关与原值一致，触摸探索已关闭。真机记录对应测试当时的构建，后续对多段说明的语义关联和提示词边界做了自动化回归。

## 未通过或未覆盖的范围

- **G05 人工读屏体验待复核。** 现有证据可核对服务状态、焦点、步进与播放结果，不能判定实际语音是否完整、节奏是否清楚或真机触摸探索能否独立完成操作。该项不计通过。
- **视觉证据有范围。** 18 组均执行布局断言并保留原图，灰阶和文字细节做了抽查。未逐图人工检查每个字形，也没有在不同厂商的设备上重复所有组合。
- **兼容和模型验证有范围。** 旧格式在当前客户端回放，未覆盖旧版安装包。自动选择和重试用固定回复验算，未比较真实服务商的首轮出卡率。测试结果不代表任一模型在所有题目上都会生成卡片。
- **调课预览未操作用户数据。** E6 对模拟课表的完整序列化字段执行打开、取消、重开前后的比较。周网格在同一时段内容相互覆盖或字号过大时改为按日期列明细，以保留原安排和拟变更。
