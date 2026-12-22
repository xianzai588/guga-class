import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// 选照片统一走系统照片选择器。file_picker 的图片类型在 Android 上发 ACTION_PICK，
/// 小米等机型会交给文件管理。系统没有照片选择器时由插件退回系统文档选择。
ImagePicker photoPicker() {
  final platform = ImagePickerPlatform.instance;
  if (platform is ImagePickerAndroid) platform.useAndroidPhotoPicker = true;
  return ImagePicker();
}

/// 选一张照片，返回可读的本地路径，取消时为 null。
Future<String?> pickPhoto() async => (await photoPicker().pickImage(
  source: ImageSource.gallery,
  requestFullMetadata: false,
))?.path;
