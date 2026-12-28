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
  late RequestResult<List<OpenTonicList>> listsRequest;
  late List<OpenTonicList> lists;
  final addListNameController = TextEditingController();
  NetworkStatus networkStatus = NetworkStatus.loading();

  @override
  void initState() {
    super.initState();
    initStateAsync().catchError((e) {
      setState(() {
        pageState = PageState.error(e);
        networkStatus = NetworkStatus.error(e);
      });
    });
  }

  Future<void> initStateAsync() async {
    setState(() {
      pageState = PageState.loading();
      networkStatus = NetworkStatus.loading();
    });

    openTonicAPI = await OpenTonicAPI.fromSharedPrefs();

    listsRequest = (await openTonicAPI.getLists())
        .onChanged((newLists) {
          setState(() {
            lists = newLists;
          });
        })
        .onError(() {
          setState(() {
            networkStatus = NetworkStatus.error("");
          });
        })
        .onSuccess((newNetworkStatus) {
          setState(() {
            networkStatus = newNetworkStatus;
          });
        });
    lists = listsRequest.data;
    setState(() {
      pageState = PageState.ready();
    });
  }

  @override
  AppBar buildAppBar(BuildContext context) {
    return AppBar(
      title: Row(
        spacing: 16,
        children: [
          const Text("OpenTonic"),
          NetworkStatus.asWidget(networkStatus),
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
              initStateAsync();
            }
          },
        ),
      ],
    );
  }

  @override
  Future<void> onErrorRefresh() async {
    return initStateAsync();
  }

  @override
  Widget buildReady(BuildContext context) {
    return Scaffold(
      appBar: buildAppBar(context),
      body: () {
        List<Widget> listItems = lists.map((list) {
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
            initStateAsync();
          },
          child: ListView(children: listItems),
        );
      }(),
      floatingActionButton: () {
        if (!networkStatus.isSuccess()) return null;
        return FloatingActionButton(
          child: Icon(Icons.add),
          onPressed: () async {
            final changed =
                await showDialog(
                  context: context,
                  builder: (context) => AddListPage(),
                ) ??
                false;
            if (changed) initStateAsync();
          },
        );
      }(),
    );
  }
}
