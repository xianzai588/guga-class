import 'package:flutter/material.dart';

import 'ui.dart';

enum GuideAction { importSchedule, addCourse }

class GettingStarted extends StatelessWidget {
  const GettingStarted({super.key, required this.firstLaunch});

  final bool firstLaunch;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    return IosGroupedPage(
      title: '使用教程',
      showBack: !firstLaunch,
      actions: [
        if (firstLaunch)
          IosTextButton('跳过', onPressed: () => Navigator.pop(context)),
      ],
      maxWidth: 560,
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 20),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/branding/app-icon.jpg',
                width: 84,
                height: 84,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '欢迎使用咕嘎课程表',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '不用注册，课表保存在手机上',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: ios.secondary),
          ),
          const SizedBox(height: 26),
          const IosGroup(
            children: [
              IosInfoRow(
                Icons.school_rounded,
                Color(0xFF3478F6),
                '添加第一门课',
                '搜索学校并登录教务系统，核对预览后导入。也可以用课表文件，或点「＋」手动加课。',
              ),
              IosInfoRow(
                Icons.schedule_rounded,
                Color(0xFFFF9F0A),
                '核对开学日期和作息',
                '在「设置」里确认「开学第一周」，再到「教学周与作息」核对上下课时间。',
              ),
              IosInfoRow(
                Icons.calendar_month_rounded,
                Color(0xFF34C759),
                '查看每天的安排',
                '在「今天」左右滑动切换日期，点课程看教室和老师。点底栏「课表」查看整周安排。',
              ),
            ],
          ),
          const SizedBox(height: 22),
          IosGroup(
            footer: firstLaunch ? '以后可在「设置」里重看使用教程。' : null,
            children: [
              IosRow(
                title: '去导入课表',
                titleColor: primary,
                icon: Icons.download_rounded,
                tint: primary,
                chevron: true,
                onTap: () => Navigator.pop(context, GuideAction.importSchedule),
              ),
              IosRow(
                title: '手动添加课程',
                icon: Icons.add_rounded,
                tint: const Color(0xFF5E5CE6),
                chevron: true,
                onTap: () => Navigator.pop(context, GuideAction.addCourse),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
