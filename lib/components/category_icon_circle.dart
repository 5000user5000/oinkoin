import 'dart:core';

import 'package:flutter/material.dart';
import 'package:piggybank/services/csv-category-style.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/theme/astra-colors.dart';

class CategoryIconCircle extends StatelessWidget {
  final String? categoryName;
  final String? iconEmoji;
  final IconData? iconDataFromDefaultIconSet;
  final Color? backgroundColor;
  final IconData? overlayIcon;
  final IconData? topOverlayIcon;
  final String? topOverlayEmoji;
  final Color? topOverlayBackgroundColor;
  final double mainIconSize;
  final double overlayIconSize;
  final double circleSize;

  CategoryIconCircle({
    this.categoryName,
    this.iconEmoji,
    this.iconDataFromDefaultIconSet,
    this.backgroundColor,
    this.overlayIcon = null,
    this.topOverlayIcon = null,
    this.topOverlayEmoji,
    this.topOverlayBackgroundColor,
    this.mainIconSize = 20.0,
    this.overlayIconSize = 15.0,
    this.circleSize = 40.0,
  });

  // Helper function to build the main icon container
  Widget _buildMainIcon(
      BuildContext context, Color? iconColor, Color backgroundColor) {
    final chosen = StickerCatalog.parseSticker(iconEmoji);
    final sticker = chosen != null
        ? StickerCatalog.assetFor(chosen)
        : CsvCategoryStyle.stickerFor(categoryName, iconDataFromDefaultIconSet,
            this.backgroundColor, iconEmoji);
    if (sticker != null) return StickerImage(asset: sticker, size: circleSize);
    final badge = StickerCatalog.parseBadge(iconEmoji);
    if (badge != null) {
      return BadgeImage(
          color: Color(badge.color), text: badge.text, size: circleSize);
    }
    return Container(
      width: circleSize,
      height: circleSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backgroundColor,
      ),
      child: iconEmoji != null
            ?
            Center(
              child: Text(
                iconEmoji!, // Display the emoji
                style: TextStyle(
                  fontSize: mainIconSize, // Adjust the emoji size
                ),
              ),
            )
            : Icon(
          iconDataFromDefaultIconSet, // Fallback to the icon
          size: mainIconSize,
          color: iconColor ?? Theme.of(context).colorScheme.onSurface,
        ),
    );
  }

  // Helper function to build the bottom-right overlay icon container
  Widget _buildOverlayIcon(
      BuildContext context, IconData overlayIcon, bool iconBackground) {
    return Transform.translate(
      offset: Offset(circleSize - 10, circleSize - 16),
      child: Container(
        width: circleSize / 2,
        height: circleSize / 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: iconBackground
              ? Theme.of(context).colorScheme.surface
              : Theme.of(context).colorScheme.surfaceContainer.withValues(alpha: 0.8),
        ),
        child: Icon(
          overlayIcon,
          size: overlayIconSize,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }

  // Helper function to build the top-right overlay icon container (symmetric to bottom)
  Widget _buildTopOverlayIcon(
      BuildContext context, IconData? overlayIcon, String? overlayEmoji,
      bool iconBackground) {
    final hasCustomBackground = topOverlayBackgroundColor != null;
    return Transform.translate(
      offset: Offset(circleSize - 10, -(circleSize / 2 - 16)),
      child: Container(
        width: circleSize / 2,
        height: circleSize / 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: topOverlayBackgroundColor ??
              (iconBackground
                  ? Theme.of(context).colorScheme.surface
                  : Theme.of(context)
                      .colorScheme
                      .surfaceContainer
                      .withValues(alpha: 0.8)),
        ),
        child: overlayEmoji != null
            ? Center(
                child: Text(overlayEmoji,
                    style: TextStyle(fontSize: overlayIconSize)),
              )
            : Icon(
                overlayIcon,
                size: overlayIconSize,
                color: hasCustomBackground
                    ? Colors.white
                    : Theme.of(context).colorScheme.onSurface,
              ),
      ),
    );
  }

  // Main function for building icons with or without overlays
  Widget _buildLeadingIcon(BuildContext context,
      {IconData? overlayIcon, IconData? topOverlayIcon}) {
    var iconColor = iconEmoji == null
        ? (backgroundColor != null
            ? Colors.white
            : Theme.of(context).colorScheme.onSurface)
        : Theme.of(context).colorScheme.onSurface;
    return Stack(
      children: [
        _buildMainIcon(
          context,
          iconColor,
          backgroundColor ?? Theme.of(context).colorScheme.surface,
        ),
        if (overlayIcon != null)
          _buildOverlayIcon(context, overlayIcon, backgroundColor != null),
        if (topOverlayIcon != null || topOverlayEmoji != null)
          _buildTopOverlayIcon(context, topOverlayIcon, topOverlayEmoji,
              backgroundColor != null),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _buildLeadingIcon(context,
        overlayIcon: overlayIcon, topOverlayIcon: topOverlayIcon);
  }
}

/// One of the built-in pictures. Decoded at display size to keep long lists
/// and the picker light on memory.
class StickerImage extends StatelessWidget {
  final String asset;
  final double size;

  const StickerImage({super.key, required this.asset, required this.size});

  @override
  Widget build(BuildContext context) {
    final plate = AstraColors.of(context).iconPlate;
    final pixels =
        (size * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, 192);
    return Container(
      width: size,
      height: size,
      padding: plate.a == 0 ? null : EdgeInsets.all(size * .07),
      decoration: BoxDecoration(
        color: plate,
        borderRadius: BorderRadius.circular(size * .26),
      ),
      child: Image.asset(
        asset,
        cacheWidth: pixels,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => Icon(Icons.category, size: size * .6),
      ),
    );
  }
}

/// A character or emoji on a colored tile, for names without a picture.
class BadgeImage extends StatelessWidget {
  final Color color;
  final String text;
  final double size;

  const BadgeImage(
      {super.key, required this.color, required this.text, required this.size});

  @override
  Widget build(BuildContext context) {
    const outline = Color(0xFF624A42);
    return ExcludeSemantics(
      child: Container(
        width: size * .86,
        height: size * .86,
        margin: EdgeInsets.all(size * .07),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size * .24),
          border: Border.all(color: outline, width: size * .045),
        ),
        child: Text(
          text,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: outline,
            fontSize: size * (text.length > 1 ? .32 : .42),
            height: 1.1,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
