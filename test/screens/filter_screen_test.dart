import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter_photobooth/config/photo_filters.dart';
import 'package:flutter_photobooth/screens/filter_screen.dart';
import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_photobooth/widgets/button_sound_scope.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'selection_screen_test.dart' show kTransparentImage;

const photos = ['p1.jpg', 'p2.jpg', 'p3.jpg', 'p4.jpg'];

void main() {
  late List<PhotoFilter> nexts;
  late int startOvers;
  late List<ButtonSound> sounds;

  Future<void> pumpScreen(
    WidgetTester tester, {
    PhotoFilter initial = PhotoFilter.original,
    List<PhotoFilter>? filters,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    nexts = [];
    startOvers = 0;
    sounds = [];
    await tester.pumpWidget(
      ButtonSoundScope(
        onPlay: sounds.add,
        child: MaterialApp(
          home: FilterScreen(
            photoPaths: photos,
            initial: initial,
            filters: filters,
            imageFor: (_) => MemoryImage(Uint8List.fromList(kTransparentImage)),
            onNext: nexts.add,
            onStartOver: () => startOvers++,
          ),
        ),
      ),
    );
  }

  Finder look(PhotoFilter f) => find.byKey(ValueKey('look-${f.id}'));

  bool isSelected(WidgetTester tester, PhotoFilter f) =>
      tester.getSemantics(look(f)).flagsCollection.isSelected ==
      ui.Tristate.isTrue;

  /// How many of the 4 big photos are drawn through a colour filter.
  int filteredPhotos(WidgetTester tester) => [
    for (final p in photos)
      find.descendant(
        of: find.byKey(ValueKey('look-photo-$p')),
        matching: find.byType(ColorFiltered),
      ),
  ].where((f) => tester.any(f)).length;

  testWidgets('every look as a tile; Original selected; photos plain', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('Pick your look'), findsOneWidget);
    for (final f in PhotoFilter.presets) {
      expect(look(f), findsOneWidget, reason: f.id);
      expect(find.text(f.label), findsOneWidget);
    }
    expect(isSelected(tester, PhotoFilter.original), isTrue);
    expect(isSelected(tester, PhotoFilter.film), isFalse);
    expect(filteredPhotos(tester), 0);
    // Every tile but Original shows its look.
    expect(
      find.descendant(
        of: look(PhotoFilter.film),
        matching: find.byType(ColorFiltered),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull, reason: 'no overflow at 1080p');
  });

  testWidgets('a look tile plays the select sound', (tester) async {
    await pumpScreen(tester);
    await tester.tap(look(PhotoFilter.film));
    await tester.tap(look(PhotoFilter.film));
    expect(sounds, [ButtonSound.select, ButtonSound.select]);
  });

  testWidgets('tapping a look selects it and filters every photo', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(look(PhotoFilter.film));
    await tester.pump();
    expect(isSelected(tester, PhotoFilter.film), isTrue);
    expect(isSelected(tester, PhotoFilter.original), isFalse);
    expect(filteredPhotos(tester), 4);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('look-photo-p1.jpg')),
        matching: find.byKey(const Key('film-grain')),
      ),
      findsOneWidget,
      reason: 'Film adds grain',
    );

    await tester.tap(look(PhotoFilter.sepia));
    await tester.pump();
    expect(filteredPhotos(tester), 4);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('look-photo-p1.jpg')),
        matching: find.byKey(const Key('film-grain')),
      ),
      findsNothing,
      reason: 'Sepia has no grain',
    );

    await tester.tap(look(PhotoFilter.original));
    await tester.pump();
    expect(filteredPhotos(tester), 0);
  });

  testWidgets('Next reports the chosen look', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Next: Choose Template'));
    await tester.tap(look(PhotoFilter.blackAndWhite));
    await tester.pump();
    await tester.tap(find.text('Next: Choose Template'));
    expect(nexts, [PhotoFilter.original, PhotoFilter.blackAndWhite]);
  });

  testWidgets('initial look and a custom list', (tester) async {
    await pumpScreen(
      tester,
      initial: PhotoFilter.sepia,
      filters: [PhotoFilter.original, PhotoFilter.sepia],
    );
    expect(isSelected(tester, PhotoFilter.sepia), isTrue);
    expect(look(PhotoFilter.film), findsNothing);
    expect(filteredPhotos(tester), 4);
  });

  testWidgets('Start Over', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Start Over'));
    await tester.pumpAndSettle();
    expect(startOvers, 0, reason: 'asks first');
    await tester.tap(find.byKey(const Key('confirm-start-over')));
    await tester.pumpAndSettle();
    expect(startOvers, 1);
    expect(nexts, isEmpty);
  });
}
