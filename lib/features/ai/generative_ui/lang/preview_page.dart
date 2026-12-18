import 'package:flutter/material.dart';

import '../../../../ui.dart';
import 'lang_view.dart';
import 'preview_examples.dart';

class GugaPreviewPage extends StatelessWidget {
  const GugaPreviewPage({super.key});

  @override
  Widget build(BuildContext context) => IosGroupedPage(
    title: '图解开发预览',
    body: ListView.builder(
      padding: const EdgeInsets.only(bottom: 48),
      itemCount: gugaPreviewExamples.length,
      itemBuilder: (context, i) {
        final sample = gugaPreviewExamples[i];
        return IosGroup(
          header: '${i + 1} · ${sample.name}',
          children: [
            GugaLangView(sample.source, key: ValueKey('lang-preview-$i')),
            IosDisclosure(
              key: ValueKey('source-$i'),
              icon: Icons.code_rounded,
              tint: const Color(0xFF149478),
              title: '查看源码',
              expandedTitle: '收起源码',
              child: SelectableText(
                sample.source,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
