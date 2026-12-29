import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:langkah_karier/core/widgets/fade_through_tab_switcher.dart';

void main() {
  testWidgets(
    'FadeThroughTabSwitcher: tidak pernah tumpang-tindih, tahan rapid tap, dan menjaga posisi scroll',
    (tester) async {
      var selected = 0;
      late StateSetter setHostState;
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Scaffold(
                body: FadeThroughTabSwitcher(
                  currentIndex: selected,
                  itemCount: 4,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ListView.builder(
                        key: const PageStorageKey('tab0_list'),
                        controller: scrollController,
                        itemCount: 40,
                        itemBuilder: (_, i) => SizedBox(
                          height: 60,
                          child: Text('Tab0 Item $i'),
                        ),
                      );
                    }
                    return Center(child: Text('Halaman Tab $index'));
                  },
                ),
              );
            },
          ),
        ),
      );

      // Scroll Tab 0 ke bawah
      scrollController.jumpTo(300);
      await tester.pump();
      expect(scrollController.offset, 300);

      // Pindah ke Tab 1
      setHostState(() => selected = 1);
      await tester.pump();

      // Pada 50ms (fase fade-out 0..98ms): hanya Tab 0 yang aktif (sedang fade-out), Tab 1 masih Offstage!
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Tab0 Item 5'), findsOneWidget);
      expect(find.text('Halaman Tab 1'), findsNothing);

      // Pada 140ms (fase fade-in 98..280ms): Tab 0 sudah Offstage, hanya Tab 1 yang terlihat!
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('Tab0 Item 5'), findsNothing);
      expect(find.text('Halaman Tab 1'), findsOneWidget);

      // Rapid tab switching (1 -> 2 -> 3) di tengah animasi
      setHostState(() => selected = 2);
      await tester.pump(const Duration(milliseconds: 40));
      setHostState(() => selected = 3);
      await tester.pumpAndSettle();

      expect(find.text('Halaman Tab 3'), findsOneWidget);
      expect(find.text('Halaman Tab 1'), findsNothing);
      expect(find.text('Halaman Tab 2'), findsNothing);

      // Kembali ke Tab 0 -> posisi scroll 300 tetap terjaga!
      setHostState(() => selected = 0);
      await tester.pumpAndSettle();
      expect(scrollController.offset, 300);
    },
  );
}
