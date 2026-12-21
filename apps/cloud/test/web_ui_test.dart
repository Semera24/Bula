// The shared web frame's tables, search helpers and dates (no database).
import 'package:bula_cloud/src/web_ui.dart';
import 'package:test/test.dart';

void main() {
  final rows = [
    for (var i = 1; i <= 60; i++)
      Row(['Row $i', '${i * 10}'], {'name': 'Row $i', 'n': i}),
  ];
  const cols = [Col('name', 'Name'), Col('n', 'Number', numeric: true)];

  String table(String query) => dataTable(
    uri: Uri.parse('/owner/staff$query'),
    cols: cols,
    rows: rows,
    defaultSort: 'n',
  );

  test('pages of 25, a pager, other parameters kept', () {
    final first = table('?day=2026-12-19');
    expect(first, contains('Showing 1–25 of 60'));
    expect(first, contains('>Row 25<'));
    expect(first, isNot(contains('>Row 26<')));
    expect(first, contains('href="/owner/staff?day=2026-12-19&amp;page=2"'));
    final last = table('?day=2026-12-19&page=3');
    expect(last, contains('Showing 51–60 of 60'));
    expect(last, contains('<span class="cur" aria-current="page">3</span>'));
    // Out of range falls back to the nearest page.
    expect(table('?page=99'), contains('Showing 51–60 of 60'));
    expect(table('?page=x'), contains('Showing 1–25 of 60'));
  });

  test('sort by any column, both ways; unknown columns ignored', () {
    final desc = table('?sort=n&dir=desc');
    expect(desc.indexOf('>Row 60<'), lessThan(desc.indexOf('>Row 59<')));
    expect(desc, contains('aria-sort="descending"'));
    // Sorting goes back to page 1 and keeps the other parameters.
    final link = RegExp(r'href="([^"]*sort=name[^"]*)"')
        .firstMatch(table('?day=1&page=2'))![1]!;
    expect(link, contains('day=1'));
    expect(link, isNot(contains('page=')));
    // Text sorts as text: "Row 10" before "Row 2".
    final byName = table('?sort=name&dir=asc');
    expect(byName.indexOf('>Row 10<'), lessThan(byName.indexOf('>Row 2<')));
    expect(table('?sort=evil'), contains('>Row 1<'));
  });

  test('a filter box only for longer tables; empty tables say so', () {
    expect(table(''), contains('data-filter="tbl"'));
    final empty = dataTable(
      uri: Uri.parse('/x'),
      cols: cols,
      rows: const [],
      empty: 'Nothing yet.',
    );
    expect(empty, contains('Nothing yet.'));
    expect(empty, isNot(contains('data-filter')));
    expect(empty, isNot(contains('class="pager"')));
  });

  test('search helpers', () {
    expect(likeAnywhere('50%_off\\'), r'%50\%\_off\\%');
    expect(highlight('Tigist <b>', 'tig'), '<mark>Tig</mark>ist &lt;b&gt;');
    expect(highlight('a&b', ''), 'a&amp;b');
    expect(
      safeBack('/owner/staff?sort=name', '/owner'),
      '/owner/staff?sort=name',
    );
    expect(safeBack('https://evil.example/owner', '/owner'), '/owner');
    expect(safeBack('//evil.example/owner', '/owner'), '/owner');
    expect(safeBack('/ownerx', '/owner'), '/owner');
    expect(safeBack('/admin/team', '/owner'), '/owner');
    expect(safeBack(null, '/admin'), '/admin');
  });

  test('dates in Addis time', () {
    final t = DateTime.utc(2026, 12, 20, 22, 5); // 01:05 on the 21st, Addis
    expect(fmtDate(t), '21 Dec 2026');
    expect(fmtDateTime(t), '21 Dec 2026, 01:05');
    expect(fmtTime(t), '01:05');
  });

  test('the frame escapes what it is given and works without the script', () {
    final html = frame(
      lang: 'en',
      theme: 'dark',
      title: '<Title>',
      area: '/owner',
      areaName: 'Café <A>',
      nav: const [
        NavGroup('Money', [
          NavItem('payments', '/owner/payments', 'Payments', 'payments'),
        ]),
      ],
      active: 'payments',
      body: '<p>body</p>',
      userName: 'Made-up <Owner>',
      userRole: 'Owner',
      csrf: 'abc',
      searchAction: '/owner/search',
      searchQuery: '"><x>',
    );
    expect(html, contains('data-theme="dark"'));
    expect(html, contains('&lt;Title&gt;'));
    expect(html, contains('Café &lt;A&gt;'));
    expect(html, contains('Made-up &lt;Owner&gt;'));
    expect(html, contains('value="&quot;&gt;&lt;x&gt;"'));
    expect(html, contains('class="on" aria-current="page"'));
    // Search, sign-out and theme are plain forms.
    expect(html, contains('<form class="search" role="search" method="get"'));
    expect(html, contains('action="/owner/logout"'));
    expect(html, contains('name="back" value="/owner"'));
    expect(html, isNot(contains('<script>')));
  });
}
