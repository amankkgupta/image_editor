import 'package:flutter/material.dart';
import 'package:imageeditor/src/app.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const _pagePadding = 20.0;
  static const _gridGap = 12.0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(ImageCompressorApp.appName),
        actions: const [AppBarMenuButton()],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              const ListTile(
                title: Text(
                  'Tools',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _MenuTile(
                title: 'Compress',
                icon: Icons.compress_outlined,
                onTap: () => _open(context, AppRoutes.compress),
              ),
              _MenuTile(
                title: 'Convert',
                icon: Icons.transform_outlined,
                onTap: () => _open(context, AppRoutes.convert),
              ),
              _MenuTile(
                title: 'Image to PDF',
                icon: Icons.picture_as_pdf_outlined,
                onTap: () => _open(context, AppRoutes.imageToPdf),
              ),
              _MenuTile(
                title: 'Crop',
                icon: Icons.crop_outlined,
                onTap: () => _open(context, AppRoutes.crop),
              ),
              _MenuTile(
                title: 'Image Info',
                icon: Icons.info_outline,
                onTap: () => _open(context, AppRoutes.imageInfo),
              ),
              _MenuTile(
                title: 'Resize',
                icon: Icons.photo_size_select_large_outlined,
                onTap: () => _open(context, AppRoutes.resize),
              ),
              _MenuTile(
                title: 'Merge Images',
                icon: Icons.collections_outlined,
                onTap: () => _open(context, AppRoutes.mergeImages),
              ),
              _MenuTile(
                title: 'Collage',
                icon: Icons.grid_on_outlined,
                onTap: () => _open(context, AppRoutes.collage),
              ),
              _MenuTile(
                title: 'Round Corners',
                icon: Icons.rounded_corner_outlined,
                onTap: () => _open(context, AppRoutes.roundCorners),
              ),
              _MenuTile(
                title: 'Passport Size',
                icon: Icons.badge_outlined,
                onTap: () => _open(context, AppRoutes.passportSize),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(_pagePadding),
          child: SingleChildScrollView(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 420;
                final itemWidth = isCompact
                    ? constraints.maxWidth
                    : (constraints.maxWidth - _gridGap) / 2;

                return Wrap(
                  spacing: _gridGap,
                  runSpacing: _gridGap,
                  children: [
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Compress',
                        description: 'Compress image files.',
                        icon: Icons.compress_outlined,
                        onTap: () => _open(context, AppRoutes.compress),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Convert',
                        description: 'Convert image formats.',
                        icon: Icons.transform_outlined,
                        onTap: () => _open(context, AppRoutes.convert),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Image to PDF',
                        description: 'Convert images into PDF.',
                        icon: Icons.picture_as_pdf_outlined,
                        onTap: () => _open(context, AppRoutes.imageToPdf),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Merge Images',
                        description: 'Join images vertically or horizontally.',
                        icon: Icons.collections_outlined,
                        onTap: () => _open(context, AppRoutes.mergeImages),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Collage',
                        description: 'Arrange photos for posts and stories.',
                        icon: Icons.grid_on_outlined,
                        onTap: () => _open(context, AppRoutes.collage),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Round Corners',
                        description: 'Round image corners.',
                        icon: Icons.rounded_corner_outlined,
                        onTap: () => _open(context, AppRoutes.roundCorners),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Passport Size',
                        description: 'Generate passport-size image.',
                        icon: Icons.badge_outlined,
                        onTap: () => _open(context, AppRoutes.passportSize),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Crop',
                        description: 'Crop, rotate, or flip an image.',
                        icon: Icons.crop_outlined,
                        onTap: () => _open(context, AppRoutes.crop),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Resize',
                        description: 'Resize images by dimensions.',
                        icon: Icons.photo_size_select_large_outlined,
                        onTap: () => _open(context, AppRoutes.resize),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: _ToolCard(
                        title: 'Image Info',
                        description: 'View file details and EXIF metadata.',
                        icon: Icons.info_outline,
                        onTap: () => _open(context, AppRoutes.imageInfo),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, String route) {
    Navigator.of(context).pushNamed(route);
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.title,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      onTap: () {
        Scaffold.of(context).closeDrawer();
        onTap();
      },
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String description;
  final IconData icon;
  final VoidCallback onTap;

  static const _cardPadding = 18.0;
  static const _iconSize = 48.0;
  static const _iconRadius = 14.0;
  static const _rowGap = 12.0;
  static const _textGap = 4.0;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(_cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: _iconSize,
                    height: _iconSize,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6FFFB),
                      borderRadius: BorderRadius.circular(_iconRadius),
                    ),
                    child: Icon(icon, color: const Color(0xFF0F766E)),
                  ),
                  const SizedBox(width: _rowGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: _textGap),
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF475569),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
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
