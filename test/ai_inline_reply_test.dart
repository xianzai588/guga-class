import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/answer_format.dart';
import 'package:guga_schedule/features/ai/generative_ui/figure_context.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_reply.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_steps.dart';
import 'package:guga_schedule/features/ai/generative_ui/lookup.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/session.dart';

const _sum = {
  'kind':'steps','title':'逐列求和','operation':'add',
  'frames':[
    {'items':[7,4,11,'?'],'focus':2,'sources':[0,1],'note':'首列相加。'},
    {'items':[7,4,11,15],'focus':3,'sources':[1,2],'note':'再加末项。'},
  ],
};
const _bars={'kind':'bars','title':'配额','items':[7,11,8],'labels':['早','中','晚'],'unit':'箱'};
const _lookup={'kind':'lookup','title':'找数','method':'binary','target':66,'items':[1,3,6,8,12,27,49,66]};
const _quiz={'kind':'quiz','title':'哪个较大？','options':['72','54','37'],'answer':0,'explain':'比较最高位。'};

String _wrap(Map<String,dynamic> v)=> GugaUiPromptBuilder.wrap(jsonEncode(v));
InlineUiReply _setup({bool basic=false,bool allow=true})=>InlineUiReply(basic:basic,allowFigures:allow,explaining:true);
Widget _app(Map<String,dynamic> v,GugaUiStateRegistry registry,{bool streaming=false,Brightness mode=Brightness.light})=>MaterialApp(
  theme:ThemeData(platform:TargetPlatform.iOS,brightness:mode),
  home:Scaffold(body:SingleChildScrollView(child:GugaUiRenderer(
    raw:expandInlineFigure(v,basic:false),scopeKey:'case',stateRegistry:registry,
    streaming:streaming,fallback:(_)=>const Text('failed'),
  ))),
);

void main(){
  test('逐字符接收多个未知数据图，图前正文先到、闭合后就绪，后文继续',(){
    final reply=_setup();
    final one=_wrap(_sum),two=_wrap(_bars);
    final full='先解释。\n\n$one\n\n接下来比较。\n\n$two\n\n总结。';
    final firstEnd=full.indexOf(one)+one.length;
    final secondEnd=full.indexOf(two)+two.length;
    String? stable;
    for(var i=1;i<=full.length;i++){
      final visible=reply.present(full.substring(0,i),streaming:true);
      if(i>=4) expect(visible,startsWith('先解释。'));
      expect(visible, isNot(contains('"kind":"steps"')));
      expect(visible, isNot(contains('"kind":"bars"')));
      if(i<firstEnd) {
        expect(visible, isNot(contains('`')));
        expect(reply.hasFigure,isFalse);
      }else{
        stable??=visible;
        expect(visible,startsWith(stable));
        expect(visible,contains('逐列求和'));
        expect(reply.hasFigure,isTrue);
        if(i<secondEnd) expect(visible, isNot(contains('配额')));
      }
    }
    final complete=reply.present(full,streaming:false);
    expect(complete,reply.present(full,streaming:true));
    expect(complete.indexOf('接下来'),greaterThan(complete.indexOf('逐列求和')));
    expect(complete.indexOf('配额'),greaterThan(complete.indexOf('接下来')));
    expect(reply.compiledBlocks,hasLength(2));
    expect(complete,endsWith('总结。'));
    expect(figureContext(complete),isNot(contains('guga-ui')));
  });

  test('禁图、代码示例、残缺帧和不安全扩展都不能变成操作',(){
    final reply=_setup(),disabled=_setup(allow:false);
    final content=_wrap(_sum);
    expect(disabled.present('可行。\n$content',streaming:false),'可行。');
    expect(reply.present('看图。\n```guga-ui\n{"kind":"steps"',streaming:true),'看图。');
    expect(reply.composing,isTrue);
    expect(reply.present('看图。\n```guga-ui\n{"kind":"steps"',streaming:false),contains(uiFallback));
    const code='```python\nprint("guga-ui")\n```';
    expect(reply.present(code,streaming:true),code);
    expect(reply.present('一段普通的 `v` 文字。',streaming:false),'一段普通的 `v` 文字。');
    expect(reply.present('原文。\n${_wrap({..._sum,'action':'send_prompt'})}',streaming:false),'原文。\n$uiFallback');
    for(final invalid in [
      {..._lookup,'items':[5,3,4]}, {..._lookup,'target':9999999},
      {..._quiz,'answer':3}, {..._quiz,'options':['A','A']},
      {..._sum,'operation':'mul'}, {..._sum,'operation':'div'},
      {..._bars,'items':[1,-1,1]}, {..._bars,'labels':['A']},
      {..._sum,'frames':[{'items':[1,2],'focus':2,'note':'越界'}, {'items':[1,2],'focus':1,'note':'正确'}]},
    ]){
      expect(()=>expandInlineFigure(invalid,basic:false),throwsA(isA<GugaUiProtocolException>()));
    }
  });

  test('模型先写图时等待自己的引入段，不擅加客户端讲解或题目',(){
    final reply=_setup();
    final raw=_wrap(_lookup);
    expect(reply.present(raw,streaming:true),isEmpty);
    expect(reply.present('$raw\n\n先想一想',streaming:true),'先想一想');
    final text=reply.present('$raw\n\n先想一想。\n\n再继续。',streaming:true);
    expect(text,startsWith('先想一想。\n\n```guga-ui'));
    expect(text,endsWith('再继续。'));
    expect(reply.present('$raw\n\n先想一想。',streaming:false),startsWith('先想一想。'));
    expect(reply.present('只用文字回答。',streaming:false),'只用文字回答。');
  });

  test('简写均经正式解析器校验，图间互不替换，确认可见后不为自测强制再生成',() async{
    for(final basic in [true,false]){
      final reply=_setup(basic:basic);
      final docs=[_sum,_bars,_lookup,_quiz];
      for(final raw in docs){
        final jsonl=expandInlineFigure(raw,basic:basic);
        final doc=parseGugaUiJsonl(jsonl);
        validateUiRuntime(doc);
        expect(doc.nodes.values.every((n)=>!n.isDegraded && n.type!='button'),isTrue);
        final rendered=reply.present('推导。\n${_wrap(raw)}\n结论。',streaming:false);
        expect(rendered,isNot(contains(uiFallback)),reason:raw['kind'].toString());
        var attempts=0;
        final normalized=await normalizeUiAnswer(rendered,userIntent:'逐步演示',stableBlocks:reply.compiledBlocks,
          repair:(prompt)async{attempts++;return '';});
        expect(normalized,rendered);
        expect(attempts,0);
      }
    }
  });

  test('二分和顺序查找任意目标均与遍历结果一致，空区间不残留指针',(){
    for(final items in [[0],[-10,-10,-4,3,8,9,14,20],[1,4,8,10,11,14,16,17,31,42,56]]){
      for(var target=-12;target<=58;target++){
        for(final binary in [false,true]){
          final frames=lookupTrace(items,target,binary:binary);
          expect(frames.length,lessThanOrEqualTo(items.length+1));
          expect(frames.last.hit,items.contains(target));
          if(frames.last.hit){
            expect(items[frames.last.current],target);
          } else {
            expect(frames.last.empty,isTrue);
            expect(frames.last.current,-1);
          }
          for(var i=1;i<frames.length;i++){
            expect(frames[i].right-frames[i].left,lessThan(frames[i-1].right-frames[i-1].left));
          }
        }
      }
    }
  });

  testWidgets('改目标、前进、回退和流式结束保留当前位置，摘要只读取同作用域的实际数字',(tester)async{
    final reg=GugaUiStateRegistry();
    await tester.pumpWidget(_app(_lookup,reg,streaming:true));
    expect(find.text('failed'),findsNothing);
    expect(find.textContaining('小于 66'),findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(reg.currentNumbers('case')['step'],2);
    await tester.tap(find.byKey(const ValueKey('lookup-target-target')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField),'13');
    await tester.pump();
    await tester.tap(find.text('重新查找'));
    await tester.pumpAndSettle();
    expect(reg.currentNumbers('case'),{'step':1,'target':13});
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(_lookup,reg));
    await tester.pumpAndSettle();
    expect(find.textContaining('大于 13'),findsOneWidget);
    final content=_setup().present('过程。\n${_wrap(_lookup)}\n总结。',streaming:false);
    final notes=figureContext(content,current:(_)=>reg.currentNumbers('case'));
    expect(notes,contains('"当前目标":13'));
    expect(notes,contains('"当前步骤":2'));
    expect(notes, isNot(contains('guga-ui')));
    expect(reg.currentNumbers('unrelated'),isEmpty);
    final session=ChatSession('mock')..messages.add({'role':'assistant','content':content,'explanation':true});
    expect(session.context.single['content'],contains('"当前目标":66'));
    expect(session.messages.single['content'],content);
    await tester.tap(find.text('上一步'));
    await tester.pumpAndSettle();
    expect(reg.currentNumbers('case')['step'],1);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    reg.disposeAll();
  });

  testWidgets('窄屏两种主题可自测和改选，答案与操作留在本地',(tester)async{
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(320,660);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for(final mode in Brightness.values) {
      final reg=GugaUiStateRegistry();
      await tester.pumpWidget(_app(_quiz,reg,mode:mode));
      expect(find.textContaining('比较最高位'),findsNothing);
      await tester.tap(find.text('54'));
      await tester.pumpAndSettle();
      expect(find.textContaining('再想一想'),findsOneWidget);
      await tester.tap(find.text('72'));
      await tester.pumpAndSettle();
      expect(find.textContaining('答对了'),findsOneWidget);
      expect(reg.currentNumbers('case'),isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      reg.disposeAll();
      expect(tester.takeException(),isNull);
    }
  });

  testWidgets('多行等式中单独的等号不会变标题，分片期间不显示未完成的 LaTeX',(tester)async{
    const eq=r'''引入。

\[
\text{路径数}
=
\text{红色路径}+\text{蓝色路径}
\]

看 \(dp[7]\) 即可。''';
    expect(prepareAnswerMath('正文。\\[a=',streaming:true),'正文。');
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Answer(eq))));
    expect(find.textContaining('路径数 = 红色路径+蓝色路径', findRichText:true),findsWidgets);
    expect(find.textContaining(r'\text',findRichText:true),findsNothing);
    expect(find.textContaining('dp[7]',findRichText:true),findsWidgets);
  });
}
