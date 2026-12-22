import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/photo_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

class _Gallery extends ImagePickerAndroid {
  _Gallery(this.path);
  final String? path;
  final calls = <(ImageSource, bool)>[];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    calls.add((source, useAndroidPhotoPicker));
    return path == null ? null : XFile(path!);
  }
}

void main() {
  late ImagePickerPlatform previous;
  setUp(() => previous = ImagePickerPlatform.instance);
  tearDown(() => ImagePickerPlatform.instance = previous);

  test('选照片打开系统照片选择器，返回路径，取消时为 null', () async {
    final gallery = _Gallery('/tmp/a.png');
    ImagePickerPlatform.instance = gallery;
    expect(await pickPhoto(), '/tmp/a.png');
    expect(gallery.calls, [(ImageSource.gallery, true)]);

    ImagePickerPlatform.instance = _Gallery(null);
    expect(await pickPhoto(), isNull);
  });

  test('选图入口不再使用会打开文件管理的 file_picker 图片类型', () {
    final sources = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in sources) {
      expect(
        f.readAsStringSync(),
        isNot(contains('FileType.image')),
        reason: f.path,
      );
    }
  });
}
