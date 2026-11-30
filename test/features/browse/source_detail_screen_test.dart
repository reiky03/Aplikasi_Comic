import 'package:flutter_test/flutter_test.dart';

import 'package:aplikasi_komik/data/models.dart';
import 'package:aplikasi_komik/features/browse/source_detail_screen.dart';

void main() {
  Comic comic(String id, String title) =>
      Comic(id: id, title: title, src: 'Source', hue: 10, ch: 0);

  test('pagination mempertahankan urutan dan membuang ID duplikat', () {
    final merged = mergeDiscoverResults(
      [comic('a', 'A'), comic('b', 'B')],
      [comic('b', 'B duplikat'), comic('c', 'C')],
    );

    expect(merged.map((item) => item.id), ['a', 'b', 'c']);
    expect(merged[1].title, 'B');
  });

  group('computeSourceSearchQuery', () {
    test('mengembalikan text bersih jika genre null atau kosong', () {
      expect(
        computeSourceSearchQuery(text: '  Solo Leveling  ', genre: null),
        'Solo Leveling',
      );
      expect(
        computeSourceSearchQuery(text: 'Solo Leveling', genre: ''),
        'Solo Leveling',
      );
      expect(
        computeSourceSearchQuery(text: 'Solo Leveling', genre: '   '),
        'Solo Leveling',
      );
    });

    test('mengembalikan genre jika text kosong', () {
      expect(
        computeSourceSearchQuery(text: '', genre: 'Action'),
        'Action',
      );
      expect(
        computeSourceSearchQuery(text: '   ', genre: '  Romance  '),
        'Romance',
      );
    });

    test('menggabungkan text dan genre jika keduanya ada', () {
      expect(
        computeSourceSearchQuery(text: 'Leveling', genre: 'Action'),
        'Leveling Action',
      );
    });

    test('tidak menduplikasi genre jika text sudah mengandung genre tersebut', () {
      expect(
        computeSourceSearchQuery(text: 'Isekai Fantasy', genre: 'Fantasy'),
        'Isekai Fantasy',
      );
      expect(
        computeSourceSearchQuery(text: 'action hero', genre: 'Action'),
        'action hero',
      );
    });

    test('mengembalikan string kosong jika keduanya kosong', () {
      expect(
        computeSourceSearchQuery(text: '', genre: null),
        '',
      );
      expect(
        computeSourceSearchQuery(text: '   ', genre: '   '),
        '',
      );
    });
  });
}
