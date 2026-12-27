import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_source_category.dart';

void main() {
  test('explicit custom/known category remains an original bounded value', () {
    const source =
        'Создай задачу посетить выставку, Категория: 🎨 Дизайн, время: 15:00';
    final category = KeeperSourceCategory.parse(source)!;
    expect(category.text, '🎨 Дизайн');
    expect(
      source.substring(category.start, category.end),
      ', Категория: 🎨 Дизайн',
    );
    expect(
      KeeperSourceCategory.parse('поставь задачу, категория работа')?.text,
      'работа',
    );
    expect(
      KeeperSourceCategory.parse('Раздел: Наука & ИИ; дата: завтра')?.text,
      'Наука & ИИ',
    );
    expect(
      KeeperSourceCategory.parse('категория: работа время: 17:00')?.text,
      'работа',
    );
  });

  test(
    'quote-delimited literal category preserves its own punctuation and Unicode',
    () {
      final category = KeeperSourceCategory.parse(
        'Категория: «A/B, ИИ или дизайн!»; дата: завтра',
      );
      expect(category?.text, 'A/B, ИИ или дизайн!');
      expect(
        KeeperSourceCategory.parse('категория: Проект "Север"')?.text,
        'Проект "Север"',
      );
    },
  );

  test('metadata-like prose, quoted notes and titles are not categories', () {
    for (final source in [
      'Название: «категория работа»',
      'Описание: «дата завтра, категория Работа»',
      'Подзадачи: 1. «Проверить, категория Работа» 2. Написать текст',
      'место: Категория Работы',
      'Задача: изучить категорию Работа',
      'раздел математики',
    ]) {
      expect(KeeperSourceCategory.parse(source), isNull, reason: source);
    }
    expect(
      KeeperSourceCategory.parse(
        'описание: «категория: не путать»; категория: Проекты',
      )?.text,
      'Проекты',
    );
  });

  test('alternatives, malformed or competing directives fail closed', () {
    for (final source in [
      'Категория:',
      'Категория:\nДата: завтра',
      'Категория: Работа или Учёба',
      'Категория: не Работа',
      'Категория: X, Y',
      'Категория: Работа; категория: Учёба',
      'Раздел: X; категория: Y',
      'Категория: «Новая',
      'Категория: «»',
      'Категория: «Новая» потом ещё',
      'Категория: Работа? ',
      'Категория неизвестная группа',
    ]) {
      expect(
        () => KeeperSourceCategory.parse(source),
        throwsFormatException,
        reason: source,
      );
    }
  });
}
