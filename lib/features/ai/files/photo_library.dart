import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

/// 相册访问状态。limited 为 Android 14 起「只允许部分照片」。
enum PhotoAccess { granted, limited, denied }

class PhotoAlbum {
  const PhotoAlbum(this.id, this.name, this.count, [this.raw]);
  final String id, name;
  final int count;
  final Object? raw;
}

class PhotoItem {
  const PhotoItem(this.id, this.width, this.height, [this.raw]);
  final String id;
  final int width, height;
  final Object? raw;
}

/// 选图抽屉只依赖这层接口，测试可以换成内存相册。
abstract class PhotoLibrary {
  Future<PhotoAccess> access({bool request = true});
  Future<void> manageLimited();
  Future<void> openSettings();
  Future<List<PhotoAlbum>> albums();
  Future<List<PhotoItem>> page(PhotoAlbum album, int page, int size);
  Future<Uint8List?> thumbnail(PhotoItem item, int size);

  /// 按给定尺寸重新编码为 JPEG。重新编码不保留 EXIF，拍摄地点等元数据随之去掉。
  Future<Uint8List?> encode(PhotoItem item, int width, int height, int quality);

  /// 相册内容变化（新拍、删除、授权范围变化）时通知。
  void watch(void Function() onChange);
  void unwatch();
}

/// 发送尺寸：普通照片长边 2048；长截图按短边 1280，避免小字糊掉；原图长边 4096。
({int width, int height, int quality}) sendSize(
  int width,
  int height, {
  required bool original,
}) {
  if (width <= 0 || height <= 0) return (width: 0, height: 0, quality: 85);
  final long = width > height ? width : height;
  final short = width > height ? height : width;
  double scale;
  if (original) {
    scale = 4096 / long;
  } else if (long / short >= 2.2) {
    scale = 1280 / short;
    // 极长的截图仍限制长边，避免单张超过接口上限。
    if (long * scale > 8192) scale = 8192 / long;
  } else {
    scale = 2048 / long;
  }
  if (scale > 1) scale = 1;
  return (
    width: (width * scale).round().clamp(1, width),
    height: (height * scale).round().clamp(1, height),
    quality: original ? 92 : 85,
  );
}

/// 单张图片上限，与原有附件规则一致。
const maxImageBytes = 4 * 1024 * 1024;

/// 压缩到上限以内：先降质量，再缩尺寸。返回 null 表示读取失败。
Future<({Uint8List bytes, int width, int height})?> exportPhoto(
  PhotoLibrary library,
  PhotoItem item, {
  required bool original,
}) async {
  var size = sendSize(item.width, item.height, original: original);
  var quality = size.quality;
  for (var attempt = 0; attempt < 6; attempt++) {
    final bytes = await library.encode(item, size.width, size.height, quality);
    if (bytes == null || bytes.isEmpty) return null;
    if (bytes.length <= maxImageBytes) {
      return (bytes: bytes, width: size.width, height: size.height);
    }
    if (quality > 72) {
      quality = quality - 8 < 72 ? 72 : quality - 8;
    } else {
      size = (
        width: (size.width * .8).round(),
        height: (size.height * .8).round(),
        quality: quality,
      );
    }
  }
  return null;
}

class SystemPhotoLibrary implements PhotoLibrary {
  static const _option = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: false,
    ),
  );

  @override
  Future<PhotoAccess> access({bool request = true}) async {
    final state = request
        ? await PhotoManager.requestPermissionExtend(requestOption: _option)
        : await PhotoManager.getPermissionState(requestOption: _option);
    return switch (state) {
      PermissionState.authorized => PhotoAccess.granted,
      PermissionState.limited => PhotoAccess.limited,
      _ => PhotoAccess.denied,
    };
  }

  @override
  Future<void> manageLimited() =>
      PhotoManager.presentLimited(type: RequestType.image);

  @override
  Future<void> openSettings() => PhotoManager.openSetting();

  @override
  Future<List<PhotoAlbum>> albums() async {
    final paths = await PhotoManager.getAssetPathList(type: RequestType.image);
    return [
      for (final p in paths)
        PhotoAlbum(p.id, p.isAll ? '最近项目' : p.name, await p.assetCountAsync, p),
    ];
  }

  @override
  Future<List<PhotoItem>> page(PhotoAlbum album, int page, int size) async {
    final path = album.raw as AssetPathEntity;
    final assets = await path.getAssetListPaged(page: page, size: size);
    return [
      for (final a in assets)
        if (a.type == AssetType.image)
          PhotoItem(a.id, a.orientatedWidth, a.orientatedHeight, a),
    ];
  }

  @override
  Future<Uint8List?> thumbnail(PhotoItem item, int size) =>
      (item.raw as AssetEntity).thumbnailDataWithSize(
        ThumbnailSize.square(size),
        quality: 80,
      );

  @override
  Future<Uint8List?> encode(
    PhotoItem item,
    int width,
    int height,
    int quality,
  ) => (item.raw as AssetEntity).thumbnailDataWithSize(
    ThumbnailSize(width, height),
    quality: quality,
  );

  void Function()? _listener;
  void _relay(Object _) => _listener?.call();

  @override
  void watch(void Function() onChange) {
    _listener = onChange;
    PhotoManager.addChangeCallback(_relay);
    PhotoManager.startChangeNotify();
  }

  @override
  void unwatch() {
    PhotoManager.removeChangeCallback(_relay);
    PhotoManager.stopChangeNotify();
    _listener = null;
  }
}
