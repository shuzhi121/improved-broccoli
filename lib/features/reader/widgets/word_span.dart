import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

/// 分词结果：一个单词或空白/标点片段
class WordPiece {
  final String text;
  final bool isWord; // true=英语单词, false=空白/标点
  WordPiece(this.text, this.isWord);
}

/// 将英文文本拆分为单词数组（保留空白和标点位置）
List<WordPiece> splitWords(String text) {
  final pieces = <WordPiece>[];
  final buffer = StringBuffer();
  bool? buildingWord;

  for (int i = 0; i < text.length; i++) {
    final char = text[i];
    final isLetter = RegExp("[a-zA-Z'\\-]").hasMatch(char);

    if (buildingWord == null) {
      buildingWord = isLetter;
      buffer.write(char);
    } else if (buildingWord == isLetter) {
      buffer.write(char);
    } else {
      pieces.add(WordPiece(buffer.toString(), buildingWord));
      buffer.clear();
      buildingWord = isLetter;
      buffer.write(char);
    }
  }

  if (buffer.isNotEmpty) {
    pieces.add(WordPiece(buffer.toString(), buildingWord ?? false));
  }

  return pieces;
}

/// 构建可点击单词的 TextSpan 列表
/// [onTapWord] 点击单词时的回调，传入被点击的单词文本
List<InlineSpan> buildWordSpans({
  required String text,
  required void Function(String word) onTapWord,
  TextStyle? baseStyle,
  Color? highlightColor,
}) {
  final pieces = splitWords(text);
  final spans = <InlineSpan>[];

  for (final piece in pieces) {
    if (piece.isWord) {
      spans.add(TextSpan(
        text: piece.text,
        style: baseStyle,
        recognizer: TapGestureRecognizer()
          ..onTap = () => onTapWord(piece.text),
      ));
    } else {
      spans.add(TextSpan(
        text: piece.text,
        style: baseStyle,
      ));
    }
  }

  return spans;
}

/// 从段落中提取所有英语单词（去重，用于批量查词）
Set<String> extractWords(String text) {
  final words = <String>{};
  final matches = RegExp("[a-zA-Z'\\-]+").allMatches(text);
  for (final m in matches) {
    final word = m.group(0)!.trim().toLowerCase();
    if (word.isNotEmpty) words.add(word);
  }
  return words;
}
