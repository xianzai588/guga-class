# 小米手环 7 离线课表（实验版）

适用于小米手环 7 的 Zepp OS 1.0 小程序环境，按 192 × 480 的可用区域布局。未针对 7 Pro 或其他型号适配。此分支的导出功能尚未在实体手环上验证。

## 把课表装到手环

1. 在手机上使用本分支构建的咕嘎。独立测试版「咕嘎手环版」与原版分别存储数据。已有课表可从原版「设置 → 课表与存档」左滑课表，选择「分享 → 咕嘎存档」，再在测试版同页选择「从其他位置导入…」。
2. 在测试版「设置 → 课表与存档」左滑要导出的课表，点「分享 → 小米手环 7」。用系统分享菜单保存或打开 `课表名-band7.bin`。文件里有明文课名、教室、考试科目、地点和时间，请勿公开上传。
3. 通过支持小米手环 7 **小程序安装**的工具（例如米坛的表盘自定义工具）选取该文件并传输。先核对设备型号、应用名和可能的覆盖提示。如果工具只能刷固件，请停止。具体入口和兼容性取决于工具版本和手环固件，可参考[米坛安装教程](https://www.bandbbs.cn/threads/5237/)。
4. 在手环的应用列表打开「咕嘎课表」。再次导出沿用相同应用 ID，手环同时保留一张课表。调整课程或考试后需要重新导出和安装。没有蓝牙自动同步、后台提醒或教务登录。

打开时自动定位正在进行或下一项安排，顶部是当前北京时间，下方是所选课次的日期和星期。页面按分钟刷新。「上一节」「下一节」跨日期查看相邻安排，「回到现在」恢复自动定位。长课名和地点分两行，过长时省略中间部分以保留教室号。全部结束后仍可查看上一节。

## 从电脑生成

在仓库根目录运行。需要与[主项目](../README.md#开发与构建)相同的 Flutter 环境。电脑和手机共用同一个打包函数。下列命令把输出写入已被 Git 忽略的 `output/`，重复执行会替换同名文件。

```powershell
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
flutter pub get --enforce-lockfile

# 示例课表，以本周为第一周，输出 output/guga-band7-demo.bin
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
- `assets/mi_band_7/` 包含设备入口、清单、页面和图标。图标由本仓库 Android mdpi 图标经 [ZMake](https://github.com/melianmiko/zmake) 编码为 TGA-32，设备包内按约定命名为 `assets/icon.png`。包结构参考 [Smart Band 7 开发说明](https://mmk.pw/en/posts/sb7_dev/)。
- 设备端按 [Zepp OS 1.0 TIME](https://docs.zepp.com/docs/1.0/reference/device-app-api/hmSensor/sensorId/TIME/) 读取时间。Node 测试模拟时钟和控件接口。实机仍需检查安装、图标与中文字形、分钟刷新、按钮、右滑退出和覆盖更新。
