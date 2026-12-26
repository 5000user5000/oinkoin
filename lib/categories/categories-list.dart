import 'package:piggybank/components/floating-bar/floating-bar-body.dart';
import 'package:flutter/material.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/categories/category-editor-page.dart';
import 'package:piggybank/helpers/list-utility-functions.dart';
import 'package:piggybank/i18n.dart';

import '../components/category_icon_circle.dart';

class CategoriesList extends StatefulWidget {
  /// CategoriesList fetches the categories of a given categoryType (input parameter)
  /// and renders them using a vertical ListView.

  final List<Category?> categories;
  final void Function()? callback;

  /// Called with the categories in their new order after a drag. Null hides
  /// the drag handles.
  final void Function(List<Category?>)? onReorder;

  CategoriesList(this.categories, {this.callback, this.onReorder});

  @override
  CategoriesListState createState() => CategoriesListState();
}

class CategoriesListState extends State<CategoriesList> {
  @override
  void initState() {
    super.initState();
  }

  final _biggerFont = const TextStyle(fontSize: 16.0);

  Widget _buildCategories() {
    final categories = widget.categories;
    final onReorder = widget.onReorder;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: categories.length,
      onReorderItem: (from, to) =>
          onReorder?.call(moveListItem(categories, from, to)),
      // The page has an "add category" button: keep the last row above it.
      padding: withBottomBarClearance(
        context,
        const EdgeInsets.fromLTRB(6, 6, 6, 6 + bottomBarFabSpace),
      ),
      itemBuilder: (context, i) => Column(
        key: ValueKey(categories[i]!.name),
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCategory(
            categories[i]!,
            handle: onReorder == null || categories.length < 2
                ? null
                : ReorderableDragStartListener(
                    index: i,
                    child: Tooltip(
                      message: 'Drag to change the order'.i18n,
                      child: const SizedBox.square(
                        dimension: 48,
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  ),
          ),
          if (i < categories.length - 1) const Divider(height: 1),
        ],
      ),
    );
  }

  Widget _buildCategory(Category category, {Widget? handle}) {
    return InkWell(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => CategoryEditorPage(category: category),
          ),
        );
        if (widget.callback != null) widget.callback!();
      },
      child: Opacity(
        opacity: category.isArchived ? 0.8 : 1.0, // Dim the tile
        child: ListTile(
          leading: CategoryIconCircle(
            categoryName: category.name,
            iconEmoji: category.iconEmoji,
            iconDataFromDefaultIconSet: category.icon,
            backgroundColor: category.color,
            overlayIcon: category.isArchived ? Icons.archive : null,
          ),
          title: Text(category.name!, style: _biggerFont),
          trailing: handle,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      alignment: Alignment.topCenter,
      child: widget.categories.isEmpty
          ? Column(
              children: <Widget>[
                Image.asset('assets/images/no_entry_2.png', width: 200),
                Text(
                  "No categories yet.".i18n,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17.0),
                ),
              ],
            )
          : _buildCategories(),
    );
  }
}
