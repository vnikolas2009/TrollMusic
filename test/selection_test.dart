import 'package:flutter_test/flutter_test.dart';
import 'package:trollmusic/core/utils/selection.dart';

void main() {
  test('allSelected', () {
    expect(allSelected({'a', 'b'}, ['a', 'b']), isTrue);
    expect(allSelected({'a'}, ['a', 'b']), isFalse);
    expect(allSelected({'a'}, const []), isFalse);
  });

  test('toggleSelectAll выбирает все видимые, затем снимает их', () {
    final first = toggleSelectAll({'x'}, ['a', 'b']);
    expect(first, {'x', 'a', 'b'});
    final second = toggleSelectAll(first, ['a', 'b']);
    expect(second, {'x'}); // невидимый выбор не тронут
  });

  test('toggleSelectAll при частичном выборе выбирает остальные', () {
    expect(toggleSelectAll({'a'}, ['a', 'b', 'c']), {'a', 'b', 'c'});
    expect(toggleSelectAll({'a'}, const []), {'a'});
  });

  test('matchesQuery', () {
    expect(matchesQuery('', ['Song']), isTrue);
    expect(matchesQuery('  ', ['Song']), isTrue);
    expect(matchesQuery('song art', ['My Song', 'Artist']), isTrue);
    expect(matchesQuery('SONG', ['my song']), isTrue);
    expect(matchesQuery('song zzz', ['My Song', 'Artist']), isFalse);
  });
}
