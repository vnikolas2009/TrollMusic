/// Все ли элементы из [visible] выбраны (для пустого списка — нет).
bool allSelected(Set<String> selected, Iterable<String> visible) =>
    visible.isNotEmpty && visible.every(selected.contains);

/// «Выбрать все» / «Снять выбор» для видимых элементов: если выбраны все
/// видимые, они снимаются, иначе выбираются. Выбор невидимых (например,
/// скрытых поиском) не меняется.
Set<String> toggleSelectAll(Set<String> selected, Iterable<String> visible) {
  final next = {...selected};
  if (allSelected(selected, visible)) {
    next.removeAll(visible);
  } else {
    next.addAll(visible);
  }
  return next;
}

/// Подходит ли строка поиска: каждое слово запроса встречается в одном из
/// полей (без учёта регистра). Пустой запрос подходит всему.
bool matchesQuery(String query, Iterable<String> fields) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final haystack = fields.map((f) => f.toLowerCase()).join('\n');
  return words.every(haystack.contains);
}
