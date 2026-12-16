import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:guga_schedule/features/ai/files/photo_library.dart';

/// 1×1 的 PNG，测试里用作缩略图和导出结果。
final tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// 内存相册：不碰平台通道，记录每次导出的尺寸和质量。
class FakePhotoLibrary implements PhotoLibrary {
  FakePhotoLibrary({
    this.count = 24,
    this.state = PhotoAccess.granted,
    Set<String>? failing,
  }) : failing = failing ?? {};

  final int count;
  PhotoAccess state;
  final Set<String> failing;
  final encoded = <({String id, int width, int height, int quality})>[];
  int accessRequests = 0, settingsOpened = 0;
  Completer<void>? hold;

  late final items = [
    for (var i = 0; i < count; i++)
      PhotoItem('p$i', i == 3 ? 1080 : 4000, i == 3 ? 6000 : 3000),
  ];

  @override
  Future<PhotoAccess> access({bool request = true}) async {
    if (request) accessRequests++;
    return state;
  }

  @override
  Future<void> manageLimited() async {}

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<List<PhotoAlbum>> albums() async => [
    PhotoAlbum('all', '最近项目', count),
    const PhotoAlbum('shots', '截图', 0),
  ];

  @override
  Future<List<PhotoItem>> page(PhotoAlbum album, int page, int size) async {
    if (album.id != 'all') return [];
    return items.skip(page * size).take(size).toList();
  }

  @override
  Future<Uint8List?> thumbnail(PhotoItem item, int size) async => tinyPng;

  @override
  Future<Uint8List?> encode(
    PhotoItem item,
    int width,
    int height,
    int quality,
  ) async {
    await hold?.future;
    encoded.add((id: item.id, width: width, height: height, quality: quality));
    if (failing.contains(item.id)) return null;
    return tinyPng;
  }

  @override
  void watch(void Function() onChange) {}

  @override
  void unwatch() {}
}
