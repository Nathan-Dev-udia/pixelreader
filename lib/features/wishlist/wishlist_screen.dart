import 'dart:io';

import 'package:flutter/material.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/book_metadata_service.dart';
import '../../core/services/collection_cover_service.dart';
import '../../models/wishlist_item.dart';

/// Aba "Quero ler" (Lista de desejos): pesquisa online de livros futuros,
/// favoritos, visualização detalhada e pastas personalizadas.
class WishlistScreen extends StatefulWidget {
  const WishlistScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
    BookMetadataService? metadataService,
  }) : _metadataService = metadataService;

  final SettingsController settingsController;
  final LibraryController libraryController;
  final BookMetadataService? _metadataService;

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final BookMetadataService _metadataService;
  final TextEditingController _searchController = TextEditingController();
  String _filterQuery = '';
  bool _favoritesOnly = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _metadataService = widget._metadataService ?? BookMetadataService();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openOnlineSearch() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _WishlistOnlineSearchSheet(
        libraryController: widget.libraryController,
        metadataService: _metadataService,
      ),
    );
  }

  Future<void> _openItemDetails(WishlistItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _WishlistItemDetailSheet(
        item: item,
        libraryController: widget.libraryController,
      ),
    );
  }

  Future<void> _createFolder() async {
    final name = await _promptFolderNameDialog(
      context: context,
      title: 'Nova pasta',
      confirmLabel: 'Criar',
    );
    if (name == null) return;
    await widget.libraryController.createWishlistFolder(name);
  }

  Future<void> _renameFolder(WishlistFolder folder) async {
    final name = await _promptFolderNameDialog(
      context: context,
      title: 'Renomear pasta',
      initialName: folder.name,
    );
    if (name == null) return;
    await widget.libraryController.renameWishlistFolder(
      folderId: folder.id,
      name: name,
    );
  }

  Future<void> _deleteFolder(WishlistFolder folder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir pasta'),
        content: Text(
          'Excluir a pasta "${folder.name}"? Os livros continuarão salvos na sua lista de desejos.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await CollectionCoverService.deleteCollectionCover(folder.coverPath);
      await widget.libraryController.deleteWishlistFolder(folder.id);
    }
  }

  Future<void> _pickFolderCover(WishlistFolder folder) async {
    final path = await CollectionCoverService.pickAndSaveCollectionCover(
      prefix: 'wishlist_folder',
      id: folder.id,
      previousPath: folder.coverPath,
    );
    if (path != null) {
      await widget.libraryController.updateWishlistFolderCoverPath(
        folderId: folder.id,
        coverPath: path,
      );
    }
  }

  Future<void> _removeFolderCover(WishlistFolder folder) async {
    await CollectionCoverService.deleteCollectionCover(folder.coverPath);
    await widget.libraryController.updateWishlistFolderCoverPath(
      folderId: folder.id,
      coverPath: null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.libraryController,
        widget.settingsController,
      ]),
      builder: (context, _) {
        final isFolderGrid = widget.settingsController.shelvesGridView;
        final allItems = widget.libraryController.wishlistItems;
        final query = _filterQuery.trim().toLowerCase();
        final filteredItems = allItems.where((item) {
          if (_favoritesOnly && !item.isFavorite) return false;
          if (query.isEmpty) return true;
          return item.title.toLowerCase().contains(query) ||
              (item.author?.toLowerCase().contains(query) ?? false) ||
              (item.genre?.toLowerCase().contains(query) ?? false);
        }).toList(growable: false);

        final folders = widget.libraryController.wishlistFolders;

        final booksTab = CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _filterQuery = value),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Filtrar lista de desejos...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: _filterQuery.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _filterQuery = '');
                                },
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                        filled: true,
                        fillColor: colorScheme.surfaceContainerLow,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: colorScheme.outline.withValues(alpha: 0.4),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: colorScheme.outline.withValues(alpha: 0.4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        FilterChip(
                          selected: !_favoritesOnly,
                          label: Text('Todos (${allItems.length})'),
                          onSelected: (_) =>
                              setState(() => _favoritesOnly = false),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          selected: _favoritesOnly,
                          label: const Text('Favoritos'),
                          avatar: Icon(
                            _favoritesOnly
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 16,
                          ),
                          onSelected: (_) => setState(
                            () => _favoritesOnly = !_favoritesOnly,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (filteredItems.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Icon(
                            _favoritesOnly
                                ? Icons.star_border_rounded
                                : Icons.favorite_outline_rounded,
                            size: 36,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          _favoritesOnly
                              ? 'Nenhum favorito na lista de desejos'
                              : allItems.isEmpty
                                  ? 'Sua lista de desejos está vazia'
                                  : 'Nenhum título encontrado',
                          style: theme.textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _favoritesOnly
                              ? 'Marque seus livros preferidos com a estrela para vê-los aqui.'
                              : 'Pesquise livros online para guardar títulos que você quer baixar ou ler no futuro.',
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 96 + bottomInset),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 165,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.49,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = filteredItems[index];
                      return _WishlistGridTile(
                        item: item,
                        libraryController: widget.libraryController,
                        onTap: () => _openItemDetails(item),
                        onToggleFavorite: () =>
                            widget.libraryController.toggleWishlistFavorite(item),
                      );
                    },
                    childCount: filteredItems.length,
                  ),
                ),
              ),
          ],
        );

        final foldersTab = folders.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Icon(
                            Icons.create_new_folder_outlined,
                            size: 36,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Pastas para leituras futuras',
                          style: theme.textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Crie pastas para separar próximos downloads, compras, séries ou recomendações.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.78),
                            height: 1.45,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : isFolderGrid
                ? GridView.builder(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 96 + bottomInset),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.78,
                    ),
                    itemCount: folders.length,
                    itemBuilder: (context, index) {
                      final folder = folders[index];
                      final folderItems = widget.libraryController
                          .wishlistItemsInFolder(folder.id);
                      return _WishlistFolderGridCard(
                        folder: folder,
                        items: folderItems,
                        libraryController: widget.libraryController,
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (context) => _WishlistFolderDetailScreen(
                              folderId: folder.id,
                              libraryController: widget.libraryController,
                              onOpenItemDetails: _openItemDetails,
                            ),
                          ),
                        ),
                        onPickCover: () => _pickFolderCover(folder),
                        onRemoveCover: () => _removeFolderCover(folder),
                        onRename: () => _renameFolder(folder),
                        onDelete: () => _deleteFolder(folder),
                      );
                    },
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 96 + bottomInset),
                    itemCount: folders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final folder = folders[index];
                      final folderItems = widget.libraryController
                          .wishlistItemsInFolder(folder.id);
                      return _WishlistFolderCard(
                        folder: folder,
                        items: folderItems,
                        libraryController: widget.libraryController,
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (context) => _WishlistFolderDetailScreen(
                              folderId: folder.id,
                              libraryController: widget.libraryController,
                              onOpenItemDetails: _openItemDetails,
                            ),
                          ),
                        ),
                        onPickCover: () => _pickFolderCover(folder),
                        onRemoveCover: () => _removeFolderCover(folder),
                        onRename: () => _renameFolder(folder),
                        onDelete: () => _deleteFolder(folder),
                      );
                    },
                  );

        return Scaffold(
          appBar: AppBar(
            title: const Text('Lista de desejos'),
            actions: <Widget>[
              if (_tabController.index == 1)
                IconButton(
                  tooltip:
                      isFolderGrid ? 'Exibir em lista' : 'Exibir em grade',
                  icon: Icon(
                    isFolderGrid
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                  ),
                  onPressed: () =>
                      widget.settingsController.setShelvesGridView(!isFolderGrid),
                ),
              IconButton(
                tooltip: 'Pesquisar livros online',
                onPressed: _openOnlineSearch,
                icon: const Icon(Icons.search_rounded),
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              tabs: const <Widget>[
                Tab(text: 'Livros'),
                Tab(text: 'Pastas'),
              ],
            ),
          ),
          floatingActionButton: _tabController.index == 0
              ? FloatingActionButton.extended(
                  onPressed: _openOnlineSearch,
                  icon: const Icon(Icons.travel_explore_rounded),
                  label: const Text('Pesquisar livros'),
                )
              : FloatingActionButton.extended(
                  onPressed: _createFolder,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('Nova pasta'),
                ),
          body: TabBarView(
            controller: _tabController,
            children: <Widget>[
              booksTab,
              foldersTab,
            ],
          ),
        );
      },
    );
  }
}

class _WishlistGridTile extends StatelessWidget {
  const _WishlistGridTile({
    required this.item,
    required this.onTap,
    required this.onToggleFavorite,
    this.libraryController,
  });

  final WishlistItem item;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final LibraryController? libraryController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final subtitleParts = <String>[
      if (item.author != null && item.author!.isNotEmpty) item.author!,
      if (item.rating != null) '★ ${item.rating!.toStringAsFixed(1)}',
    ];

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.outline.withValues(alpha: 0.55),
                      width: 0.8,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7.5),
                    child: _WishlistCoverImage(
                      item: item,
                      libraryController: libraryController,
                      cacheWidth: 360,
                      fallback: Center(
                        child: Icon(
                          Icons.menu_book_outlined,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: onToggleFavorite,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        item.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        size: 16,
                        color: item.isFavorite
                            ? colorScheme.secondary
                            : colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          if (subtitleParts.isNotEmpty)
            Text(
              subtitleParts.join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
        ],
      ),
    );
  }
}

bool _hasValidWishlistCover(String? path) =>
    path != null && path.isNotEmpty && File(path).existsSync();

class _WishlistCoverImage extends StatefulWidget {
  const _WishlistCoverImage({
    required this.item,
    required this.fallback,
    this.libraryController,
    this.width,
    this.height,
    this.cacheWidth,
  });

  final WishlistItem item;
  final Widget fallback;
  final LibraryController? libraryController;
  final double? width;
  final double? height;
  final int? cacheWidth;

  @override
  State<_WishlistCoverImage> createState() => _WishlistCoverImageState();
}

class _WishlistCoverImageState extends State<_WishlistCoverImage> {
  bool _cacheRequested = false;

  @override
  void initState() {
    super.initState();
    _scheduleCacheIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _WishlistCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.item.coverUrl != widget.item.coverUrl ||
        oldWidget.item.localCoverPath != widget.item.localCoverPath) {
      _cacheRequested = false;
      _scheduleCacheIfNeeded();
    }
  }

  void _scheduleCacheIfNeeded() {
    if (_cacheRequested || widget.libraryController == null) return;
    final url = widget.item.coverUrl;
    if (url == null || url.isEmpty) return;
    if (_hasValidWishlistCover(widget.item.localCoverPath)) return;
    _cacheRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.libraryController?.ensureWishlistCoverCached(widget.item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final localPath = widget.item.localCoverPath;
    if (_hasValidWishlistCover(localPath)) {
      return Image.file(
        File(localPath!),
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
        cacheWidth: widget.cacheWidth,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }

    final url = widget.item.coverUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }

    return widget.fallback;
  }
}

class _WishlistFolderCard extends StatelessWidget {
  const _WishlistFolderCard({
    required this.folder,
    required this.items,
    required this.onTap,
    required this.onPickCover,
    required this.onRemoveCover,
    required this.onRename,
    required this.onDelete,
    this.libraryController,
  });

  final WishlistFolder folder;
  final List<WishlistItem> items;
  final VoidCallback onTap;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveCover;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final LibraryController? libraryController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final preview = items.take(3).toList(growable: false);
    final countLabel = items.length == 1 ? '1 livro' : '${items.length} livros';
    final hasCustomCover = _hasValidWishlistCover(folder.coverPath);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              if (hasCustomCover)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 60,
                    height: 76,
                    child: Image.file(
                      File(folder.coverPath!),
                      fit: BoxFit.cover,
                      cacheWidth: 320,
                    ),
                  ),
                )
              else if (preview.isEmpty)
                Container(
                  width: 56,
                  height: 76,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.folder_outlined,
                    color: colorScheme.primary,
                  ),
                )
              else
                SizedBox(
                  width: 56 + (preview.length - 1) * 10,
                  height: 76,
                  child: Stack(
                    children: <Widget>[
                      for (int i = preview.length - 1; i >= 0; i--)
                        Positioned(
                          left: i * 10.0,
                          top: 0,
                          bottom: 0,
                          width: 52,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              color: colorScheme.surfaceContainerLow,
                              child: _WishlistCoverImage(
                                item: preview[i],
                                libraryController: libraryController,
                                cacheWidth: 240,
                                fallback: const Icon(
                                  Icons.book_outlined,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(countLabel, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'cover') onPickCover();
                  if (value == 'remove_cover') onRemoveCover();
                  if (value == 'rename') onRename();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(
                    value: 'cover',
                    child: Text('Escolher imagem'),
                  ),
                  if (hasCustomCover)
                    const PopupMenuItem<String>(
                      value: 'remove_cover',
                      child: Text('Remover imagem'),
                    ),
                  const PopupMenuItem<String>(
                    value: 'rename',
                    child: Text('Renomear'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'delete',
                    child: Text('Excluir'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WishlistFolderGridCard extends StatelessWidget {
  const _WishlistFolderGridCard({
    required this.folder,
    required this.items,
    required this.onTap,
    required this.onPickCover,
    required this.onRemoveCover,
    required this.onRename,
    required this.onDelete,
    this.libraryController,
  });

  final WishlistFolder folder;
  final List<WishlistItem> items;
  final VoidCallback onTap;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveCover;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final LibraryController? libraryController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasCustomCover = _hasValidWishlistCover(folder.coverPath);
    final countLabel = items.length == 1 ? '1 livro' : '${items.length} livros';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (hasCustomCover)
                    Image.file(
                      File(folder.coverPath!),
                      fit: BoxFit.cover,
                      cacheWidth: 480,
                    )
                  else if (items.isNotEmpty &&
                      (_hasValidWishlistCover(items.first.localCoverPath) ||
                          (items.first.coverUrl != null &&
                              items.first.coverUrl!.isNotEmpty)))
                    Container(
                      color: colorScheme.surfaceContainerLow,
                      padding: const EdgeInsets.all(10),
                      child: _WishlistCoverImage(
                        item: items.first,
                        libraryController: libraryController,
                        cacheWidth: 360,
                        fallback: Icon(
                          Icons.folder_outlined,
                          size: 38,
                          color: colorScheme.primary,
                        ),
                      ),
                    )
                  else
                    Container(
                      color: colorScheme.primary.withValues(alpha: 0.10),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.folder_outlined,
                        size: 38,
                        color: colorScheme.primary,
                      ),
                    ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Material(
                      color: colorScheme.surface.withValues(alpha: 0.85),
                      shape: const CircleBorder(),
                      child: PopupMenuButton<String>(
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        onSelected: (value) {
                          if (value == 'cover') onPickCover();
                          if (value == 'remove_cover') onRemoveCover();
                          if (value == 'rename') onRename();
                          if (value == 'delete') onDelete();
                        },
                        itemBuilder: (context) => <PopupMenuEntry<String>>[
                          const PopupMenuItem<String>(
                            value: 'cover',
                            child: Text('Escolher imagem'),
                          ),
                          if (hasCustomCover)
                            const PopupMenuItem<String>(
                              value: 'remove_cover',
                              child: Text('Remover imagem'),
                            ),
                          const PopupMenuItem<String>(
                            value: 'rename',
                            child: Text('Renomear'),
                          ),
                          const PopupMenuItem<String>(
                            value: 'delete',
                            child: Text('Excluir'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    folder.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: 'serif',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(countLabel, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WishlistOnlineSearchSheet extends StatefulWidget {
  const _WishlistOnlineSearchSheet({
    required this.libraryController,
    required this.metadataService,
  });

  final LibraryController libraryController;
  final BookMetadataService metadataService;

  @override
  State<_WishlistOnlineSearchSheet> createState() =>
      _WishlistOnlineSearchSheetState();
}

class _WishlistOnlineSearchSheetState
    extends State<_WishlistOnlineSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  List<BookMetadataCandidate> _results = const <BookMetadataCandidate>[];
  bool _isLoading = false;
  bool _hasSearched = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isLoading = true;
      _hasSearched = true;
    });
    final items = await widget.metadataService.searchMetadata(query);
    if (!mounted) return;
    setState(() {
      _results = items;
      _isLoading = false;
    });
  }

  Future<void> _saveCandidate(BookMetadataCandidate candidate) async {
    final enriched = candidate.rating == null
        ? await widget.metadataService.enrichCandidateRating(candidate)
        : candidate;
    final added =
        await widget.libraryController.addCandidateToWishlist(enriched);
    if (mounted && added != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"${added.title}" adicionado à lista de desejos.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnimatedBuilder(
      animation: widget.libraryController,
      builder: (context, _) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.82,
          minChildSize: 0.48,
          maxChildSize: 0.95,
          builder: (context, scrollController) {
            return Column(
              children: <Widget>[
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.outline.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _search(),
                          decoration: const InputDecoration(
                            hintText: 'Nome do livro ou autor...',
                            isDense: true,
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.search_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _isLoading ? null : _search,
                        child: const Text('Buscar'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : !_hasSearched
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'Pesquise qualquer livro para salvar na sua lista de desejos.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : _results.isEmpty
                              ? const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text(
                                      'Nenhum resultado encontrado. Tente outro título ou adicione o autor.',
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  controller: scrollController,
                                  padding: EdgeInsets.only(
                                    bottom: 16 + bottomInset,
                                  ),
                                  itemCount: _results.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final item = _results[index];
                                    final saved = widget.libraryController
                                        .isCandidateInWishlist(item);
                                    final meta = <String>[
                                      if (item.author != null) item.author!,
                                      if (item.genre != null) item.genre!,
                                      if (item.publishedYear != null)
                                        '${item.publishedYear}',
                                      if (item.rating != null)
                                        '★ ${item.rating!.toStringAsFixed(1)}',
                                    ];

                                    return ListTile(
                                      leading: item.coverUrl != null
                                          ? ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Image.network(
                                                item.coverUrl!,
                                                width: 42,
                                                height: 60,
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, _, _) =>
                                                    const Icon(
                                                  Icons.book_outlined,
                                                ),
                                              ),
                                            )
                                          : const Icon(Icons.book_outlined),
                                      title: Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        meta.isNotEmpty
                                            ? meta.join(' • ')
                                            : item.source,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: saved
                                          ? FilledButton.tonalIcon(
                                              onPressed: null,
                                              icon: const Icon(
                                                Icons.check_rounded,
                                                size: 16,
                                              ),
                                              label: const Text('Salvo'),
                                            )
                                          : FilledButton.tonalIcon(
                                              onPressed: () =>
                                                  _saveCandidate(item),
                                              icon: const Icon(
                                                Icons.add_rounded,
                                                size: 16,
                                              ),
                                              label: const Text('Salvar'),
                                            ),
                                    );
                                  },
                                ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _WishlistItemDetailSheet extends StatelessWidget {
  const _WishlistItemDetailSheet({
    required this.item,
    required this.libraryController,
  });

  final WishlistItem item;
  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnimatedBuilder(
      animation: libraryController,
      builder: (context, _) {
        WishlistItem? current;
        for (final entry in libraryController.wishlistItems) {
          if (entry.id == item.id) {
            current = entry;
            break;
          }
        }
        if (current == null) {
          return const SizedBox.shrink();
        }
        final activeItem = current;

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (context, scrollController) {
            return ListView(
              controller: scrollController,
              padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + bottomInset),
              children: <Widget>[
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outline.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                  child: Container(
                    width: 170,
                    height: 248,
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colorScheme.outline.withValues(alpha: 0.55),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: _WishlistCoverImage(
                        item: activeItem,
                        libraryController: libraryController,
                        cacheWidth: 540,
                        fallback: const Icon(
                          Icons.menu_book_outlined,
                          size: 42,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  activeItem.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                if (activeItem.author != null &&
                    activeItem.author!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    activeItem.author!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurface.withValues(alpha: 0.8),
                    ),
                  ),
                ],
                if (activeItem.publishedYear != null ||
                    activeItem.rating != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    children: <Widget>[
                      if (activeItem.publishedYear != null)
                        Text(
                          '${activeItem.publishedYear}',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (activeItem.rating != null)
                        Text(
                          activeItem.ratingsCount != null &&
                                  activeItem.ratingsCount! > 0
                              ? '★ ${activeItem.rating!.toStringAsFixed(1)} (${activeItem.ratingsCount})'
                              : '★ ${activeItem.rating!.toStringAsFixed(1)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
                if (localizeGenresToPortuguese(activeItem.genre)
                    case final localizedGenre?) ...<Widget>[
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.secondary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        localizedGenre,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colorScheme.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => libraryController
                            .toggleWishlistFavorite(activeItem),
                        icon: Icon(
                          activeItem.isFavorite
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                        ),
                        label: Text(
                          activeItem.isFavorite ? 'Favoritado' : 'Favoritar',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: activeItem.id == null
                            ? null
                            : () => _openFolderPickerForItem(
                                  context,
                                  activeItem,
                                  libraryController,
                                ),
                        icon: const Icon(Icons.folder_outlined),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Organizar em pastas',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Sinopse',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: 'serif',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      (activeItem.synopsis != null &&
                              activeItem.synopsis!.isNotEmpty)
                          ? activeItem.synopsis!
                          : 'Sinopse indisponível para este título.',
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (activeItem.id != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.error,
                    ),
                    onPressed: () async {
                      Navigator.of(context).pop();
                      await libraryController.removeWishlistItem(activeItem.id!);
                    },
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Remover da lista de desejos'),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

Future<void> _openFolderPickerForItem(
  BuildContext context,
  WishlistItem item,
  LibraryController libraryController,
) async {
  final itemId = item.id;
  if (itemId == null) return;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (sheetContext) {
      return AnimatedBuilder(
        animation: libraryController,
        builder: (context, _) {
          final folders = libraryController.wishlistFolders;
          final memberIds = libraryController.wishlistFolderIdsForItem(itemId);
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  title: const Text(
                    'Pastas da lista de desejos',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TextButton.icon(
                    onPressed: () async {
                      final name = await _promptFolderNameDialog(
                        context: context,
                        title: 'Nova pasta',
                        confirmLabel: 'Criar',
                      );
                      if (name == null) return;
                      final folder =
                          await libraryController.createWishlistFolder(name);
                      if (folder != null) {
                        await libraryController.toggleWishlistItemInFolder(
                          folderId: folder.id,
                          itemId: itemId,
                        );
                      }
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Nova'),
                  ),
                ),
                const Divider(height: 1),
                if (folders.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 24, 24, 32),
                    child: Text(
                      'Nenhuma pasta criada ainda. Toque em "+ Nova" para criar.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: folders.length,
                      itemBuilder: (context, index) {
                        final folder = folders[index];
                        return CheckboxListTile(
                          value: memberIds.contains(folder.id),
                          title: Text(folder.name),
                          onChanged: (_) =>
                              libraryController.toggleWishlistItemInFolder(
                            folderId: folder.id,
                            itemId: itemId,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}

class _WishlistFolderDetailScreen extends StatelessWidget {
  const _WishlistFolderDetailScreen({
    required this.folderId,
    required this.libraryController,
    required this.onOpenItemDetails,
  });

  final int folderId;
  final LibraryController libraryController;
  final Future<void> Function(WishlistItem item) onOpenItemDetails;

  Future<void> _openAddItemsSheet(
    BuildContext context,
    WishlistFolder folder,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final bottomInset = MediaQuery.paddingOf(sheetContext).bottom;
        return AnimatedBuilder(
          animation: libraryController,
          builder: (context, _) {
            final allItems = libraryController.wishlistItems;
            final currentIds = libraryController
                .wishlistItemsInFolder(folderId)
                .map((e) => e.id)
                .whereType<int>()
                .toSet();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.92,
              builder: (context, scrollController) {
                return Column(
                  children: <Widget>[
                    ListTile(
                      title: Text(
                        'Adicionar livros em "${folder.name}"',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: allItems.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'Sua lista de desejos ainda está vazia.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollController,
                              padding: EdgeInsets.only(bottom: 16 + bottomInset),
                              itemCount: allItems.length,
                              itemBuilder: (context, index) {
                                final item = allItems[index];
                                final itemId = item.id;
                                if (itemId == null) {
                                  return const SizedBox.shrink();
                                }
                                return CheckboxListTile(
                                  value: currentIds.contains(itemId),
                                  title: Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    item.author ?? item.source,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onChanged: (_) => libraryController
                                      .toggleWishlistItemInFolder(
                                    folderId: folderId,
                                    itemId: itemId,
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: libraryController,
      builder: (context, _) {
        WishlistFolder? folder;
        for (final f in libraryController.wishlistFolders) {
          if (f.id == folderId) {
            folder = f;
            break;
          }
        }
        if (folder == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Pasta')),
            body: const Center(child: Text('Pasta removida.')),
          );
        }

        final activeFolder = folder;
        final items = libraryController.wishlistItemsInFolder(folderId);
        final hasCover = _hasValidWishlistCover(activeFolder.coverPath);

        return Scaffold(
          appBar: AppBar(
            title: Text(activeFolder.name),
            actions: <Widget>[
              IconButton(
                tooltip: 'Escolher imagem da pasta',
                icon: const Icon(Icons.add_photo_alternate_outlined),
                onPressed: () async {
                  final path =
                      await CollectionCoverService.pickAndSaveCollectionCover(
                    prefix: 'wishlist_folder',
                    id: activeFolder.id,
                    previousPath: activeFolder.coverPath,
                  );
                  if (path != null) {
                    await libraryController.updateWishlistFolderCoverPath(
                      folderId: activeFolder.id,
                      coverPath: path,
                    );
                  }
                },
              ),
              if (hasCover)
                IconButton(
                  tooltip: 'Remover imagem da pasta',
                  icon: const Icon(Icons.hide_image_outlined),
                  onPressed: () async {
                    await CollectionCoverService.deleteCollectionCover(
                      activeFolder.coverPath,
                    );
                    await libraryController.updateWishlistFolderCoverPath(
                      folderId: activeFolder.id,
                      coverPath: null,
                    );
                  },
                ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openAddItemsSheet(context, activeFolder),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Adicionar livros'),
          ),
          body: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Esta pasta está vazia.\nToque em "Adicionar livros" para organizar seus desejos.',
                      style: theme.textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    96 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Card(
                      child: ListTile(
                        onTap: () => onOpenItemDetails(item),
                        leading:
                            _hasValidWishlistCover(item.localCoverPath) ||
                                    (item.coverUrl != null &&
                                        item.coverUrl!.isNotEmpty)
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: _WishlistCoverImage(
                                      item: item,
                                      libraryController: libraryController,
                                      width: 44,
                                      height: 62,
                                      cacheWidth: 180,
                                      fallback: const Icon(Icons.book_outlined),
                                    ),
                                  )
                                : const Icon(Icons.book_outlined),
                        title: Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          item.author ?? item.source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: item.id == null
                            ? null
                            : IconButton(
                                tooltip: 'Remover da pasta',
                                icon: const Icon(Icons.close_rounded, size: 20),
                                onPressed: () => libraryController
                                    .toggleWishlistItemInFolder(
                                  folderId: folderId,
                                  itemId: item.id!,
                                ),
                              ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

Future<String?> _promptFolderNameDialog({
  required BuildContext context,
  required String title,
  String initialName = '',
  String confirmLabel = 'Salvar',
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _FolderNameDialog(
      title: title,
      initialName: initialName,
      confirmLabel: confirmLabel,
    ),
  );
}

class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({
    required this.title,
    required this.initialName,
    required this.confirmLabel,
  });

  final String title;
  final String initialName;
  final String confirmLabel;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isNotEmpty) {
      Navigator.of(context).pop(trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'Ex.: Próximas compras, Saga...',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
