# 小米手环 7 离线课表（实验版）

适用于小米手环 7 的 Zepp OS 1.0 小程序环境，按 192 × 480 的可用区域布局。未针对 7 Pro 或其他型号适配。手环包 1.3.0 的页面和图标已用模拟控件检查，尚未在实体手环上复测。

## 把课表装到手环

1. 在手机上使用本分支构建的咕嘎。独立测试版「咕嘎手环版」与原版分别存储数据。已有课表可从原版「设置 → 课表与存档」左滑课表，选择「分享 → 咕嘎存档」，再在测试版同页选择「从其他位置导入…」。
2. 在测试版「设置 → 课表与存档」左滑要导出的课表，点「分享 → 小米手环 7」。用系统分享菜单保存或打开 `课表名-band7.bin`。文件里有明文课名、教室、考试科目、地点和时间，请勿公开上传。
3. 通过支持小米手环 7 **小程序安装**的工具（例如米坛的表盘自定义工具）选取该文件并传输。先核对设备型号、应用名和可能的覆盖提示。如果工具只能刷固件，请停止。具体入口和兼容性取决于工具版本和手环固件，可参考[米坛安装教程](https://www.bandbbs.cn/threads/5237/)。
4. 更新手机端后，请重新导出并安装手环包。在手环的应用列表打开「咕嘎课表」。再次导出沿用相同应用 ID，手环同时保留一张课表。调整课程或考试后需要重新导出和安装。没有蓝牙自动同步、后台提醒或教务登录。

## 在手环上查看

### 首屏 · 环绕倒计时

![课前、上课中和下课前最后一分钟的手环模拟预览](screenshots/mi-band-7-countdown.png)

打开「咕嘎课表」直接进入倒计时。它在小程序内显示，退出后不会替换系统表盘或在其他应用上悬浮。

- 中间的大数字显示距上课或下课还有多久，最后一分钟切换为秒。考试对应「距开考」「距结束」。点课名或数字打开详情。
- 沿用手机端[超级岛倒计时](../android/app/src/main/kotlin/app/guga/schedule/NextClassService.kt)的淡紫色和课前 15 分钟规则。更早时只显示分钟和灰色轨道。课前 15 分钟起，紫色从顶部顺时针填充。上课时重置，改按整节课的实际时长计算。白点沿两段直边和上下圆弧移动。
- 下课后自动转到下一项。当天没有后续安排时显示下次上课或考试的时间和地点。点「今天」或「课表」退出倒计时，点底部「倒计时」返回。切页或关闭小程序会停止秒级刷新。三个主页面各保留一组控件，切回同一时段、日期和页码时复用，重新计算剩余时间。

### 今天与课表

![手机原版与手环模拟布局对照](screenshots/mi-band-7.png)

左侧两图对照「今天」页，右侧两图对照课表。手环预览由示例包脚本和模拟控件生成，真机字体和边缘留白可能有差异。

- **今天**　顶部显示教学周和日期。点左右箭头切换日期，点中间的日期回到今天。
- **课程主卡**　课前显示「距上课」，上课后切换到「距下课」。横条按已上分钟数占总时长的比例填充，每分钟刷新。最后一节结束后显示下次安排。纸飞机直接复用手机端 `SkyFlightPainter`，颜色取自课表的课程色槽或统一配色。
- **时间轴**　主卡中的课程不会重复出现在下方。其余安排每屏两节，点「其他课程」或页码循环翻页，点课程或主卡看详情。详情页可切换上一节、下一节，点「返回」回到原视图。
- **课表**　保留原版左侧上课时间和按节次合并的彩色课程块。每屏两天、最多八节。点左右箭头依次查看周一至周二、周三至周四、周五至周六、周末，可跨周。点中间的「1-8节」切换到晚课，再点循环。点日期看当天时间轴，点色块看详情。「+」表示有重叠安排，点开查看当日列表。
- **显示限制**　课表左侧显示该屏第一天的作息。若两天跨越作息变更，点课程看当天实际时间。色块优先显示课名和教室号，详情提供更多文字空间，超长地点保留末尾。升级旧版后需重新导出手环包。

## 从电脑生成

在仓库根目录运行。需要与[主项目](../README.md#开发与构建)相同的 Flutter 环境。电脑和手机共用同一个打包函数。下列命令把输出写入已被 Git 忽略的 `output/`，重复执行会替换同名文件。

```powershell
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
flutter pub get --enforce-lockfile

# 示例课表，以本周为第十二周，输出 output/guga-band7-demo.bin
flutter test --no-pub tool/mi_band_7_test.dart

# 个人课表，输入原版导出的咕嘎存档，输出 output/guga-band7.bin
flutter test --no-pub --dart-define="GUGA_ARCHIVE=C:\课表\我的课表.guga.json" tool/mi_band_7_test.dart
```

## 构建和验证

常规 Flutter 构建保留原应用名和包名。要与原版并存，在已配置 Android SDK 和 JDK 的环境下，从仓库根目录执行以下命令。独立版包名为 `app.guga.schedule.band7`。没有正式密钥时使用本机调试签名，仅供测试。

```powershell
flutter build apk --config-only --no-pub --release --target-platform android-arm64
Push-Location android
.\gradlew.bat -PgugaBandPreview=true -Ptarget-platform=android-arm64 -Psplit-per-abi=true -Ptarget=lib/main.dart -Ptree-shake-icons=true assembleRelease
Pop-Location
# 安装包在 build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

在仓库根目录检查导出、分享菜单和手环页面逻辑。

```powershell
flutter test --no-pub test/mi_band_7_test.dart test/widget_test.dart
node --test tool/mi_band_7.test.cjs
```

- `lib/platform/mi_band_7.dart` 复用 `courseOccurrences`，按调课、停课、改名和日期作息生成实际课次，再合并考试。课程和考试不包含教师、座位、备注、账号或完整存档。数据超过本项目设定的 32 KiB 预算时会拒绝导出。
- `assets/mi_band_7/` 包含设备入口、清单、页面。导出时将本仓库的 `assets/branding/app-icon.jpg` 绘制为 100 × 100 的圆形图标，四角透明，编码为 TGA-32，设备包内按约定命名为 `assets/icon.png`。包结构参考 [Smart Band 7 开发说明](https://mmk.pw/en/posts/sb7_dev/)。
- 设备端按 [Zepp OS 1.0 TIME](https://docs.zepp.com/docs/1.0/reference/device-app-api/hmSensor/sensorId/TIME/) 读取时间，用 [ARC](https://docs.zepp.com/docs/1.0/reference/device-app-api/hmUI/widget/ARC/) 和直边在连续胶囊底轨上显示进度，接缝处重叠两像素。页面使用 [GROUP](https://docs.zepp.com/docs/1.0/reference/device-app-api/hmUI/widget/GROUP/) 整组显示和隐藏。Node 测试模拟时钟和控件接口。小程序进入页面后先绘制黑色背景，再解析课表。实机仍需检查图标、首次启动画面、切页速度、圆弧接缝、边缘留白、中文字形、分钟与秒刷新、按钮、右滑退出和覆盖更新。
