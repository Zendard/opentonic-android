import 'dart:collection';

import 'package:material_ui/material_ui.dart';
import 'package:opentonic/main.dart';
import 'package:opentonic/net.dart';
import 'package:opentonic/ui/add_list_item_page.dart';
import 'package:opentonic/ui/list_categories_page.dart';
import 'package:opentonic/ui/list_settings_page.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ListPage extends StatefulWidget {
  final int listId;
  const ListPage({super.key, required this.listId});

  @override
  State<ListPage> createState() => _ListPageState();
}

enum ListItemState { unchecked, loading, checked }

class ListItemUI {
  final OpenTonicListItem listItem;
  ListItemState state;

  ListItemUI({required this.listItem, required this.state});

  static ListItemUI fromListItem(int listId, OpenTonicListItem listItem) {
    final state = listItem.checked
        ? ListItemState.checked
        : ListItemState.unchecked;

    return ListItemUI(listItem: listItem, state: state);
  }
}

class CategoryUI {
  final OpenTonicCategory category;
  final Widget icon;

  CategoryUI({required this.category, required this.icon});

  static Future<CategoryUI> fromOpenTonicAPI(
    int listId,
    int categoryId,
    Color iconFill,
    OpenTonicAPI openTonicAPI,
  ) async {
    final category = await openTonicAPI.getCategory(listId, categoryId);
    late Widget iconLocal;
    if (category.data.iconId != null) {
      final iconStr = await openTonicAPI
          .getIcon(category.data.iconId!)
          .timeout(RequestResult.networkTimeout);

      final iconFilter = ColorFilter.mode(iconFill, BlendMode.srcIn);
      iconLocal = SvgPicture.string(iconStr, colorFilter: iconFilter);
    } else {
      iconLocal = Icon(Icons.category);
    }

    return CategoryUI(category: category.data, icon: iconLocal);
  }

  static Future<CategoryUI> fromCategory(
    OpenTonicCategory category,
    Color iconFill,
    OpenTonicAPI openTonicAPI,
  ) async {
    late Widget iconLocal;
    if (category.iconId != null) {
      final iconStr = await openTonicAPI.getIcon(category.iconId!);

      final iconFilter = ColorFilter.mode(iconFill, BlendMode.srcIn);
      iconLocal = SvgPicture.string(iconStr, colorFilter: iconFilter);
    } else {
      iconLocal = Icon(Icons.category);
    }

    return CategoryUI(category: category, icon: iconLocal);
  }
}

class _ListPageState extends State<ListPage> with OpenTonicPageState {
  late OpenTonicList list;
  List<ListItemUI>? listItems;
  HashMap<int, CategoryUI>? categories;
  late OpenTonicAPI openTonicAPI;
  late String? user;
  NetworkStatus networkStatus = NetworkStatus.loading();

  @override
  void initState() {
    super.initState();
    initStateAsync(context).catchError((e) {
      setState(() {
        pageState = PageState.error(e);
        networkStatus = NetworkStatus.error(e);
      });
    });
  }

  Future<void> initStateAsync(BuildContext context) async {
    setState(() {
      listItems = null;
      categories = null;
      networkStatus = NetworkStatus.loading();
      pageState = PageState.loading();
    });
    final prefs = await SharedPreferences.getInstance();
    user = prefs.getString("username");
    openTonicAPI = await OpenTonicAPI.fromSharedPrefs();

    final listResult = (await openTonicAPI.getList(widget.listId))
        .onChanged((newList) {
          setState(() {
            list = newList;
          });
        })
        .onSuccess((status) {
          setState(() {
            networkStatus = status;
          });
        })
        .onError(() {
          setState(() {
            networkStatus = NetworkStatus.error("");
          });
        });

    setState(() {
      list = listResult.data;
      pageState = PageState.ready();
    });

    () async {
      final localListItems = (await openTonicAPI.getListItems(widget.listId))
          .onError(() {
            setState(() {
              networkStatus = NetworkStatus.error("Failed to get listItems");
            });
          })
          .onChanged((localListItems) {
            setState(() {
              List<ListItemUI> listItemsUI = List.empty(growable: true);
              if (!context.mounted) return;

              for (var listItem in localListItems) {
                final listItemUI = ListItemUI.fromListItem(
                  widget.listId,
                  listItem,
                );
                listItemsUI.add(listItemUI);
              }
              listItems = listItemsUI;
              setState(() {
                listItems;
              });
            });
          });
      List<ListItemUI> listItemsUI = List.empty(growable: true);
      if (!context.mounted) return;

      for (var listItem in localListItems.data) {
        final listItemUI = ListItemUI.fromListItem(widget.listId, listItem);
        listItemsUI.add(listItemUI);
      }
      listItems = listItemsUI;
      setState(() {
        listItems;
      });
    }();

    () async {
      final localCategories = (await openTonicAPI.getCategories(widget.listId))
          .onError(() {
            setState(() {
              networkStatus = NetworkStatus.error("Failed to get categories");
            });
          })
          .onChanged((localCategories) async {
            localCategories.sort(
              (a, b) => a.orderIndex.compareTo(b.orderIndex),
            );

            HashMap<int, CategoryUI> categoriesUI = HashMap();
            if (!context.mounted) return;
            final colorScheme = ColorScheme.of(context);

            for (var category in localCategories) {
              try {
                categoriesUI[category.id] = await CategoryUI.fromCategory(
                  category,
                  colorScheme.primary,
                  openTonicAPI,
                );
              } catch (e) {
                setState(() {
                  pageState = PageState.error(e);
                });
              }
            }

            categories = categoriesUI;
            setState(() {
              categories;
            });
          });
      localCategories.data.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));

      HashMap<int, CategoryUI> categoriesUI = HashMap();
      if (!context.mounted) return;
      final colorScheme = ColorScheme.of(context);

      for (var category in localCategories.data) {
        try {
          categoriesUI[category.id] = await CategoryUI.fromCategory(
            category,
            colorScheme.primary,
            openTonicAPI,
          );
        } catch (e) {
          categoriesUI[category.id] = CategoryUI(
            category: category,
            icon: Icon(Icons.cloud_off),
          );
        }
      }

      setState(() {
        categories = categoriesUI;
      });
    }();
  }

  String addedOnToString(DateTime addedOn) {
    if (DateTime.now().difference(addedOn) <= Duration(days: 1)) {
      return "at ${addedOn.hour.toString().padLeft(2, "0")}:${addedOn.minute.toString().padLeft(2, "0")}";
    } else {
      return "on ${addedOn.day.toString().padLeft(2, "0")}/${addedOn.month.toString().padLeft(2, "0")}";
    }
  }

  void _showListItemBottomSheet(int listItemIndex) {
    final listItem = listItems![listItemIndex].listItem;
    showModalBottomSheet(
      context: context,
      builder: (context) => BottomSheet(
        onClosing: () {
          setState(() {
            pageState = PageState.loading();
          });
          setState(() async {
            await initStateAsync(context);
          });
        },
        builder: (context) => Container(
          padding: EdgeInsets.all(32),
          child: Column(
            spacing: 16,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 16,
                children: [
                  Expanded(
                    child: Text(listItem.name, style: TextStyle(fontSize: 32)),
                  ),
                  SizedBox.square(
                    dimension: 48,
                    child: () {
                      return IconButton.filledTonal(
                        icon: Center(
                          child: categories![listItem.categoryId]!.icon,
                        ),
                        onPressed: !networkStatus.isSuccess()
                            ? null
                            : () => _showChangeCategoryDialog(
                                listItemIndex,
                                context,
                              ),
                      );
                    }(),
                  ),
                ],
              ),
              Text(
                "Added by ${listItem.addedBy} ${addedOnToString(listItem.addedOn)}",
              ),
              IconButton.filled(
                icon: () {
                  if (listItems![listItemIndex].state ==
                      ListItemState.loading) {
                    return CircularProgressIndicator();
                  }
                  return Icon(Icons.delete);
                }(),
                style: IconButton.styleFrom(
                  backgroundColor: ColorScheme.of(context).error,
                ),

                onPressed: !networkStatus.isSuccess()
                    ? null
                    : () async {
                        setState(() {
                          listItems![listItemIndex].state =
                              ListItemState.loading;
                        });

                        if (!context.mounted) return;
                        Navigator.of(context).pop();

                        await openTonicAPI.deleteListItem(
                          widget.listId,
                          listItem.id,
                        );

                        setState(() {
                          listItems!.removeAt(listItemIndex);
                        });
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showChangeCategoryDialog(
    int listItemIndex,
    BuildContext context,
  ) async {
    final listItemUI = listItems![listItemIndex];

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text("Choose a category"),
        children: () {
          var categoriesList = categories!.values.toList();
          categoriesList.sort(
            (a, b) => a.category.orderIndex.compareTo(b.category.orderIndex),
          );
          return categoriesList
              .map(
                (categoryUI) => SimpleDialogOption(
                  onPressed: () async {
                    if (!context.mounted) return;
                    Navigator.of(context).pop();
                    Navigator.of(context).pop();

                    setState(() {
                      listItems![listItemIndex].state = ListItemState.loading;
                    });

                    await openTonicAPI.updateProduct(
                      widget.listId,
                      listItemUI.listItem.productId,
                      null,
                      categoryUI.category.id,
                    );

                    final listItem = await openTonicAPI.getListItem(
                      widget.listId,
                      listItemUI.listItem.id,
                    );

                    final localListItemUI = ListItemUI.fromListItem(
                      widget.listId,
                      listItem.data,
                    );

                    setState(() {
                      listItems![listItemIndex] = localListItemUI;
                    });
                  },
                  child: Row(
                    spacing: 16,
                    children: [
                      SizedBox.square(
                        dimension: 48,
                        child: IconButton.filledTonal(
                          onPressed: () async {
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            Navigator.of(context).pop();

                            setState(() {
                              listItems![listItemIndex].state =
                                  ListItemState.loading;
                            });

                            await openTonicAPI.updateProduct(
                              widget.listId,
                              listItemUI.listItem.productId,
                              null,
                              categoryUI.category.id,
                            );

                            final listItem = await openTonicAPI.getListItem(
                              widget.listId,
                              listItemUI.listItem.id,
                            );

                            final localListItemUI = ListItemUI.fromListItem(
                              widget.listId,
                              listItem.data,
                            );

                            setState(() {
                              listItems![listItemIndex] = localListItemUI;
                            });
                          },
                          icon: categoryUI.icon,
                        ),
                      ),
                      Text(categoryUI.category.name),
                    ],
                  ),
                ),
              )
              .toList();
        }(),
      ),
    );
  }

  Future<void> _checkListItem(int listItemIndex) async {
    final listItemUI = listItems![listItemIndex];
    setState(() {
      listItemUI.state = ListItemState.loading;
    });

    final newListItem = await openTonicAPI.updateListItem(
      widget.listId,
      listItemUI.listItem.id,
      !listItemUI.listItem.checked,
    );

    setState(() {
      listItems!.removeAt(listItemIndex);
      listItems!.add(ListItemUI.fromListItem(widget.listId, newListItem));
    });
  }

  void _deleteCheckedItems() async {
    final futures = <Future<int>>[];
    for (final listItemUI in listItems!) {
      if (listItemUI.state != ListItemState.checked) continue;

      setState(() {
        listItemUI.state = ListItemState.loading;
      });
      final future = openTonicAPI.deleteListItem(
        widget.listId,
        listItemUI.listItem.id,
      );
      futures.add(future);
    }
    await Future.wait(futures);

    setState(() {
      listItems!.removeWhere(
        (listItemUI) => listItemUI.state == ListItemState.loading,
      );
    });
  }

  @override
  Future<void> onErrorRefresh() async {
    return initStateAsync(context);
  }

  @override
  Widget buildReady(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          spacing: 16,
          children: [
            Text(list.name),
            SizedBox.square(
              dimension: 32,
              child: NetworkStatus.asWidget(networkStatus),
            ),
          ],
        ),
        actions: () {
          if (list.owner != user || !networkStatus.isSuccess()) {
            return null;
          }
          return [
            MenuAnchor(
              menuChildren: [
                MenuItemButton(
                  leadingIcon: Icon(Icons.format_list_numbered),
                  onPressed: () async {
                    final result = await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            ListCategoriesPage(listId: widget.listId),
                      ),
                    );

                    if (!result) return;

                    setState(() {
                      pageState = PageState.loading();
                    });
                    setState(() {
                      initStateAsync(context);
                    });
                  },
                  child: Text("Categories"),
                ),
                MenuItemButton(
                  leadingIcon: Icon(
                    Icons.delete,
                    color: ColorScheme.of(context).error,
                  ),
                  onPressed: _deleteCheckedItems,
                  child: Text("Delete checked items"),
                ),

                MenuItemButton(
                  leadingIcon: Icon(Icons.settings),
                  onPressed: () async {
                    final result = await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ListSettingsPage(listId: widget.listId),
                      ),
                    );

                    if (!result) return;

                    setState(() {
                      pageState = PageState.loading();
                    });
                    setState(() async {
                      initStateAsync(context);
                    });
                  },
                  child: Text("Settings"),
                ),
              ],
              builder: (_, MenuController controller, Widget? child) {
                return IconButton(
                  onPressed: () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
                  icon: const Icon(Icons.more_vert),
                );
              },
            ),
          ];
        }(),
      ),
      floatingActionButton: !networkStatus.isSuccess()
          ? null
          : FloatingActionButton(
              onPressed: () async {
                final result = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AddListItemPage(listId: widget.listId),
                  ),
                );

                if (!result) return;

                setState(() {
                  pageState = PageState.loading();
                });
                setState(() async {
                  initStateAsync(context);
                });
              },
              child: Icon(Icons.add),
            ),
      body: RefreshIndicator(
        onRefresh: () {
          return initStateAsync(context);
        },
        child: ListView(
          padding: EdgeInsets.all(16),
          children: () {
            if (listItems == null) {
              return [Center(child: CircularProgressIndicator())];
            }
            List<Widget> list = List.empty(growable: true);
            for (var i = 0; i < listItems!.length; i++) {
              final nameRaw = listItems![i].listItem.name;
              // Capitalize name
              final name = nameRaw[0].toUpperCase() + nameRaw.substring(1);
              list.add(
                Dismissible(
                  key: ValueKey(listItems![i].listItem.id),
                  background: Container(
                    color: Colors.green,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 16),
                    child: const Icon(Icons.check, color: Colors.white),
                  ),
                  secondaryBackground: Container(
                    color: Theme.of(context).colorScheme.error,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    child: Icon(
                      Icons.delete,
                      color: Theme.of(context).colorScheme.onError,
                    ),
                  ),
                  confirmDismiss: !networkStatus.isSuccess()
                      ? (_) async {
                          return false;
                        }
                      : (direction) async {
                          if (direction == DismissDirection.startToEnd) {
                            // Check item
                            await _checkListItem(i);
                            return false;
                          }
                          return true;
                        },
                  onDismissed: (direction) async {
                    final listItemUI = listItems![i];
                    setState(() {
                      listItems!.removeAt(i);
                    });

                    await openTonicAPI.deleteListItem(
                      widget.listId,
                      listItemUI.listItem.id,
                    );
                  },
                  child: ListTile(
                    title: GestureDetector(
                      onTap: () => _showListItemBottomSheet(i),
                      child: Text(name),
                    ),
                    leading: SizedBox.square(
                      dimension: 16,
                      child: () {
                        if (listItems![i].state == ListItemState.loading) {
                          return CircularProgressIndicator();
                        }

                        return Checkbox(
                          value: listItems![i].state == ListItemState.checked,
                          onChanged: !networkStatus.isSuccess()
                              ? null
                              : (_) async {
                                  _checkListItem(i);
                                },
                        );
                      }(),
                    ),
                    trailing: SizedBox.square(
                      dimension: 32,
                      child: () {
                        if (categories == null || listItems == null) {
                          return SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(),
                          );
                        }
                        return categories![listItems![i].listItem.categoryId]!
                            .icon;
                      }(),
                    ),
                  ),
                ),
              );
            }
            return list;
          }(),
        ),
      ),
    );
  }
}
