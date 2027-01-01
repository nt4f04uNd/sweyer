import 'package:material_ui/material_ui.dart';
import 'package:sweyer/sweyer.dart';

/// Pick destinations without changing the track selection underneath the sheet.
class PlaylistPicker extends StatefulWidget {
  const PlaylistPicker({super.key, required this.songs});

  final List<Song> songs;

  static Future<bool> show(BuildContext context, List<Song> songs) async {
    final added = await ShowFunctions.instance.showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      clipBehavior: Clip.antiAlias,
      builder: (_) => PlaylistPicker(songs: songs),
    );
    return added ?? false;
  }

  @override
  State<PlaylistPicker> createState() => _PlaylistPickerState();
}

class _PlaylistPickerState extends State<PlaylistPicker> with SingleTickerProviderStateMixin {
  final _selected = <int>{};
  final _search = TextEditingController();
  final _scroll = ScrollController();
  bool _searching = false;
  bool _saving = false;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _resetSearch({bool close = false}) {
    _search.clear();
    setState(() => _searching = !close);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _create() async {
    final playlist = await ShowFunctions.instance.showCreatePlaylist(this, context, initialName: _search.text.trim());
    if (!mounted || playlist == null) return;
    _selected.add(playlist.id);
    _resetSearch(close: true);
  }

  Future<void> _save(List<Playlist> targets) async {
    if (_saving || targets.isEmpty) return;
    setState(() => _saving = true);
    try {
      final failed = await ContentControl.instance.appendSongsToPlaylists(songs: widget.songs, playlists: targets);
      if (!mounted) return;
      if (failed.isEmpty) {
        Navigator.pop(context, true);
        return;
      }

      // Retrying a partial write must not add the songs twice to successful playlists.
      _selected.retainAll(failed);
      _resetSearch(close: true);
      await ShowFunctions.instance.showToast(msg: getl10n(context).oopsErrorOccurred);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final height = MediaQuery.sizeOf(context).height;
    return PopScope(
      canPop: !_saving,
      child: BackButtonListener(
        onBackButtonPressed: () async {
          if (_saving) return true;
          if (!_searching) return false;
          _resetSearch(close: true);
          return true;
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * (keyboard > 0 ? .94 : .78)),
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: SafeArea(
              top: false,
              child: StreamBuilder(
                stream: ContentControl.instance.onContentChange,
                builder: (context, snapshot) => _buildSheet(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheet(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = getl10n(context);
    final content = ContentControl.instance;
    final playlists = content.state.playlists;
    // Resolve by ID against the full, current library, including matches hidden by the query.
    final targets = playlists.where((playlist) => _selected.contains(playlist.id)).toList();
    final query = _search.text.trim();
    final results = query.isEmpty ? playlists : content.search(query, contentType: ContentType.playlist);
    final showCreate = DeviceInfoControl.instance.supportsCreatePlaylists && (query.isEmpty || results.isEmpty);
    final noMatches = query.isNotEmpty && results.isEmpty;

    return AbsorbPointer(
      absorbing: _saving,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurface.withValues(alpha: .3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          _buildHeader(context, playlists.isNotEmpty),
          Flexible(
            // Keep the sheet and search field still as the results shrink.
            child: SizedBox(
              height: kSongTileHeight(context) * (playlists.length + 1),
              child: AppScrollbar(
                controller: _scroll,
                child: CustomScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    if (showCreate)
                      SliverToBoxAdapter(
                        child: InListContentAction.persistentQueue(
                          icon: Icons.add_rounded,
                          text: l10n.newPlaylist,
                          onTap: _create,
                        ),
                      ),
                    if (noMatches)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            l10n.searchNothingFound,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      )
                    else
                      SliverList.builder(
                        itemCount: results.length,
                        itemBuilder: (context, index) => _buildPlaylist(context, results[index]),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(l10n.selected('${targets.length}'), style: theme.textTheme.titleLarge),
                  ),
                ),
                Flexible(
                  child: SizedBox(
                    height: 48,
                    width: 128,
                    child: AppButton(
                      text: l10n.done,
                      fontSize: 16,
                      loading: _saving,
                      onPressed: targets.isEmpty || _saving ? null : () => _save(targets),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool canSearch) {
    final theme = Theme.of(context);
    final l10n = getl10n(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Row(
        children: [
          if (_searching) NFBackButton(onPressed: () => _resetSearch(close: true)) else const SizedBox(width: 8),
          Expanded(
            child: _searching
                ? TextField(
                    controller: _search,
                    autofocus: true,
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 18),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: MaterialLocalizations.of(context).searchFieldLabel,
                      border: InputBorder.none,
                    ),
                    onChanged: (_) {
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                      setState(() {});
                    },
                  )
                : Semantics(
                    header: true,
                    child: Text(
                      l10n.addToPlaylist,
                      style: theme.textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
          ),
          if (_searching && _search.text.isNotEmpty)
            NFIconButton(
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              icon: const Icon(Icons.clear_rounded),
              onPressed: _resetSearch,
            )
          else if (!_searching && canSearch)
            NFIconButton(
              tooltip: l10n.search,
              icon: const Icon(Icons.search_rounded),
              onPressed: () => setState(() => _searching = true),
            ),
        ],
      ),
    );
  }

  Widget _buildPlaylist(BuildContext context, Playlist playlist) {
    final checked = _selected.contains(playlist.id);
    return MergeSemantics(
      key: ValueKey(playlist.id),
      child: Semantics(
        checked: checked,
        child: PersistentQueueTile<Playlist>(
          queue: playlist,
          small: true,
          horizontalPadding: kPersistentQueueTileHorizontalPadding,
          current: false,
          enableDefaultOnTap: false,
          onTap: () => setState(() {
            if (checked) {
              _selected.remove(playlist.id);
            } else {
              _selected.add(playlist.id);
            }
          }),
          trailing: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: checked
                  ? const SelectionCheckmark(animation: AlwaysStoppedAnimation(1), size: 24)
                  : Icon(
                      Icons.circle_outlined,
                      size: 24,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .45),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
