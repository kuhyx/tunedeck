import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';

void main() {
  testWidgets('a cover loads from where the host routes it', (tester) async {
    addTearDown(() => coverRoute = directCover);
    Future<String> shown() async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: CoverImage(fallback: SizedBox(), url: 'https://a/b.jpg'),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image)).image;
      return (image as NetworkImage).url;
    }

    expect(await shown(), 'https://a/b.jpg');
    coverRoute = (url) => '/cover?$url';
    await tester.pumpWidget(const SizedBox());
    expect(await shown(), '/cover?https://a/b.jpg');
  });
}
