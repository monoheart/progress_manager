import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 读取 .docx 正文：按段落返回文本行，每段一行。
///
/// 用于把导出的日志文件（savepoint_*.docx）读回来做导入。
/// 与 [buildDocx] 互逆；对 Word 自己生成的文件也能读（按段拼接所有 w:t 文本节点）。
List<String> readDocxText(Uint8List bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const FormatException('不是有效的日志文件（无法解压）');
  }
  ArchiveFile? doc;
  for (final f in archive.files) {
    if (f.name == 'word/document.xml') {
      doc = f;
      break;
    }
  }
  if (doc == null) {
    throw const FormatException('不是有效的日志文件（缺少 word/document.xml）');
  }

  final xml = utf8.decode(doc.content as List<int>, allowMalformed: true);
  final lines = <String>[];
  final paraRe = RegExp(r'<w:p[ >].*?</w:p>', dotAll: true);
  final textRe = RegExp(r'<w:t(?:\s[^>]*)?>(.*?)</w:t>', dotAll: true);

  for (final p in paraRe.allMatches(xml)) {
    final buf = StringBuffer();
    for (final t in textRe.allMatches(p.group(0)!)) {
      buf.write(_unescape(t.group(1)!));
    }
    lines.add(buf.toString());
  }
  return lines;
}

/// XML 实体还原（注意 &amp; 最后处理，避免二次解码）。
String _unescape(String s) => s
    .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) =>
            String.fromCharCode(int.parse(m.group(1)!, radix: 16) & 0xFFFF))
    .replaceAllMapped(
        RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m.group(1)!)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
