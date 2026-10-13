import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 生成一个最小可用的 .docx（本质是 zip 包裹的 OOXML）。
///
/// [paragraphs] 每个元素是一个自然段。
Uint8List buildDocx({required String title, required List<String> paragraphs}) {
  final body = [
    _p(title, bold: true),
    for (final line in paragraphs) _p(line),
  ].join();

  final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>$body</w:body></w:document>';

  const contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';

  const rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="word/document.xml"/></Relationships>';

  final archive = Archive()
    ..addFile(ArchiveFile.bytes('[Content_Types].xml', utf8.encode(contentTypes)))
    ..addFile(ArchiveFile.bytes('_rels/.rels', utf8.encode(rels)))
    ..addFile(ArchiveFile.bytes('word/document.xml', utf8.encode(document)));

  return ZipEncoder().encodeBytes(archive);
}

String _p(String text, {bool bold = false}) {
  final r = bold
      ? '<w:r><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">${esc(text)}</w:t></w:r>'
      : '<w:r><w:t xml:space="preserve">${esc(text)}</w:t></w:r>';
  return '<w:p>$r</w:p>';
}

/// XML 特殊字符转义，防止标题里的 & < > 破坏文档。
String esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// 导出文件名："savepoint" + 当前时间，如 savepoint_20260923_213045.docx
String exportFileName(DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'savepoint_${now.year}${two(now.month)}${two(now.day)}'
      '_${two(now.hour)}${two(now.minute)}${two(now.second)}.docx';
}
