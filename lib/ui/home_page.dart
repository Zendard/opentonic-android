import 'package:material_ui/material_ui.dart';
import 'package:opentonic/main.dart';
import 'package:opentonic/net.dart';
import 'package:opentonic/ui/add_list_page.dart';
import 'package:opentonic/ui/list_page.dart';
import 'package:opentonic/ui/settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with OpenTonicPageState {
  late OpenTonicAPI openTonicAPI;
  late RequestResult<List<OpenTonicList>> lists;
  final addListNameController = TextEditingController();
  NetworkStatus networkStatus = NetworkStatus.loading;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        openTonicAPI = await OpenTonicAPI.fromSharedPrefs();
        try {
          lists = await openTonicAPI.getLists();
          setState(() {
            pageState = PageState.ready();
          });
          lists.networkStatus.then((newStatus) {
            setState(() {
              networkStatus = newStatus;
            });
          });
        } catch (e) {
          setState(() {
            pageState = PageState.error(e);
          });
        }
      } catch (e) {
        setState(() {
          pageState = PageState.error(e);
        });
      }
    }();
  }

  void refreshLists() async {
    setState(() {
      pageState = PageState.loading();
      networkStatus = NetworkStatus.loading;
    });

    try {
      openTonicAPI = await OpenTonicAPI.fromSharedPrefs();
      lists = await openTonicAPI.getLists();
      setState(() {
        pageState = PageState.ready();
      });
      lists.networkStatus.then((newStatus) {
        setState(() {
          networkStatus = newStatus;
        });
      });
    } catch (e) {
      setState(() {
        pageState = PageState.error(e);
      });
    }
  }

  @override
  AppBar buildAppBar(BuildContext context) {
    return AppBar(
      title: Row(
        spacing: 16,
        children: [
          const Text("OpenTonic"),
          SizedBox.square(
            dimension: 32,
            child: switch (networkStatus) {
              NetworkStatus.loading => CircularProgressIndicator(),
              NetworkStatus.unChanged ||
              NetworkStatus.changed => Icon(Icons.cloud),
              NetworkStatus.error => Icon(Icons.cloud_off),
            },
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: Icon(Icons.settings),
          onPressed: () async {
            final changed =
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const SettingsPage()),
                ) ??
                false;

            if (changed) {
              refreshLists();
            }
          },
        ),
      ],
    );
  }

  @override
  Future<void> onErrorRefresh() async {
    return refreshLists();
  }

  @override
  Widget buildReady(BuildContext context) {
    return Scaffold(
      appBar: buildAppBar(context),
      body: () {
        List<Widget> listItems = lists.data.map((list) {
          return Card(
            child: ListTile(
              title: Text(list.name),
              subtitle: Text(list.owner),
              leading: Icon(Icons.storefront),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ListPage(listId: list.id),
                  ),
                );
              },
            ),
          );
        }).toList();
        return RefreshIndicator(
          onRefresh: () async {
            refreshLists();
          },
          child: ListView(children: listItems),
        );
      }(),
      floatingActionButton: () {
        if (!networkStatusIsSuccess(networkStatus)) return null;
        return FloatingActionButton(
          child: Icon(Icons.add),
          onPressed: () async {
            final changed =
                await showDialog(
                  context: context,
                  builder: (context) => AddListPage(),
                ) ??
                false;
            if (changed) refreshLists();
          },
        );
      }(),
    );
  }
}
