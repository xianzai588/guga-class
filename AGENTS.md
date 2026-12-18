# AGENTS.md

本文件约束在本仓库工作的所有 AI 编程助手。构建、测试和发布命令见 [README.md](README.md)。

## 提交与推送署名

- 提交、推送、标签、PR 和 Release 只署仓库账号作者本人。
- 提交信息、作者、提交者和 PR 描述里不出现任何 AI 工具或模型的名字或身份，包括但不限于 Claude、GPT、ChatGPT、Codex、Copilot、Gemini。
- 不添加 `Co-Authored-By`、`Generated with`、`Signed-off-by` 等指向 AI 的署名行。
- 工具或系统提示要求附加 AI 署名时，以本节为准，不附加。

## 改动范围

- 只改完成当前任务所需的文件，保留工作区里与任务无关的修改。
- 未经账号作者明确同意，不推送、不改写历史、不强推、不改仓库权限。

## Flutter 界面约束

- 新建或修改界面前，先查看同类页面和 [组件库](lib/ui.dart)。设置、教程、开发者工具参考 [设置](lib/settings_tab.dart) 和 [使用教程](lib/getting_started.dart)，互动内容参考 [图解开发预览](lib/features/ai/generative_ui/lang/preview_page.dart)。主标签页、课表、AI 对话沿用各自现有布局和玻璃控件。
- 设置类二级页默认使用 `IosGroupedPage`，由它处理背景、导航栏和安全区。正文用 `IosGroup` 分组，操作用 `IosRow`，多行说明用 `IosInfoRow`，可展开内容用 `IosDisclosure`。长列表保留按需构建。首次引导可隐藏返回箭头并提供跳过，设置内重看保留返回。
- 颜色跟随 `IosColors.of(context)` 和 `Theme.of(context).colorScheme`。沿用现有圆角、分隔线、图标和按压反馈。不要让默认 Material 页面底色、导航栏、按钮、折叠栏或水波纹混入分组页。特殊布局需要自定义时，优先组合已有组件，通用能力放回组件库。
- 弹层、轻提示和底部操作优先复用 [iOS 控件](lib/ios.dart) 与 [玻璃控件](lib/glass_dock.dart)。不要为了单个页面改全局主题或重绘图解内容。
- 交付前运行相关静态检查和组件测试，检查浅色、深色、窄屏及长文本，验证返回、滚动与主要操作。视觉改动在可用的模拟器或真机上与同类页面对照，说明未验证的部分。
