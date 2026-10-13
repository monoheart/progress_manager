import 'package:flutter/services.dart';

/// 调用 MainActivity 里的原生"另存为"对话框（ACTION_CREATE_DOCUMENT）。
///
/// Android 上 file_selector 没有实现保存对话框，所以走项目自带的渠道。
/// 返回保存后的 uri 字符串；用户取消返回 null。
class NativeSaver {
  static const _channel = MethodChannel('progress_manager/save_file');

  static Future<String?> save({
    required String suggestedName,
    required Uint8List bytes,
  }) async {
    return _channel.invokeMethod<String>('saveFile', {
      'name': suggestedName,
      'bytes': bytes,
    });
  }
}
