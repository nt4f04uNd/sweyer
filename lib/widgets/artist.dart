import 'package:sweyer/sweyer.dart';
import 'package:material_ui/material_ui.dart';

/// Component to show artist, or automatically show `Unknown artist` instead of `<unknown>`
class ArtistWidget extends StatelessWidget {
  const ArtistWidget({
    super.key,
    required this.artist,
    this.trailingText,
    this.overflow = TextOverflow.ellipsis,
    this.textStyle,
  });

  final String artist;

  /// If not null, this text will be shown after appended dot.
  final String? trailingText;
  final TextOverflow overflow;
  final TextStyle? textStyle;

  /// The default [TextStyle] used for text in this widget from the [theme].
  static TextStyle? defaultTextStyle(ThemeData theme) => theme.textTheme.titleSmall;

  @override
  Widget build(BuildContext context) {
    final l10n = getl10n(context);
    final localizedArtist = ContentUtils.localizedArtist(artist, l10n);
    final style = defaultTextStyle(Theme.of(context))?.merge(textStyle);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            localizedArtist,
            overflow: overflow,
            style: style,
          ),
        ),
        if (trailingText != null)
          Text(
            ' ${ContentUtils.dot} $trailingText',
            style: style,
          ),
      ],
    );
  }
}
