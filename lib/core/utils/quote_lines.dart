/// Выбор строк текста для карточки с цитатой.
library;

const quoteMaxLines = 6;

/// Добавляет или убирает строку [index]. Выбор остаётся отсортированным
/// по порядку в тексте; сверх [max] строк новые не добавляются.
List<int> toggleQuoteLine(List<int> selected, int index, {int max = quoteMaxLines}) {
  if (selected.contains(index)) {
    return [...selected]..remove(index);
  }
  if (selected.length >= max) return selected;
  return [...selected, index]..sort();
}

/// Текст выбранных строк; пустые строки внутри выбора пропускаются.
List<String> quoteTexts(List<String> lines, List<int> selected) => [
      for (final i in selected)
        if (i >= 0 && i < lines.length && lines[i].trim().isNotEmpty) lines[i].trim(),
    ];
