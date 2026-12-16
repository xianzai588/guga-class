import 'package:flutter/material.dart';

import '../../../../ios.dart';
import 'lang_view.dart';
import 'preview_examples.dart';

class GugaPreviewPage extends StatelessWidget {
  const GugaPreviewPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: IosColors.of(context).page,
    appBar: AppBar(title: const Text('图解开发预览')),
    body: SafeArea(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
        itemCount: gugaPreviewExamples.length,
        separatorBuilder: (_, _) => const SizedBox(height: 24),
        itemBuilder: (context, i) {
          final sample = gugaPreviewExamples[i];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${i + 1}  ${sample.name}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              GugaLangView(sample.source, key: ValueKey('lang-preview-$i')),
              ExpansionTile(
                title: const Text('查看源码'),
                tilePadding: EdgeInsets.zero,
                children: [
                  SelectableText(
                    sample.source,
                    style: const TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}
