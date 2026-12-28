import 'dart:convert';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';

const supportedOpentonicVersion = "1.0.0";

enum NetworkStatusState { unChanged, changed, error, loading }

class NetworkStatus<dataType> {
  final NetworkStatusState _state;
  final dataType? _data;
  final dynamic _error;

  NetworkStatus(this._state, this._data, this._error);

  NetworkStatus.unChanged(this._data)
    : _state = NetworkStatusState.unChanged,
      _error = null;
  NetworkStatus.changed(this._data)
    : _state = NetworkStatusState.changed,
      _error = null;
  NetworkStatus.error(dynamic error)
    : _state = NetworkStatusState.error,
      _data = null,
      _error = error;
  NetworkStatus.loading()
    : _state = NetworkStatusState.loading,
      _data = null,
      _error = null;

  bool isUnChanged() => _state == NetworkStatusState.unChanged;
  bool isChanged() => _state == NetworkStatusState.changed;
  bool isError() => _state == NetworkStatusState.error;
  bool isLoading() => _state == NetworkStatusState.loading;
  bool isSuccess() =>
      _state == NetworkStatusState.changed ||
      _state == NetworkStatusState.unChanged;

  NetworkStatusState getState() => _state;

  dataType? getData() {
    if (_state == NetworkStatusState.changed ||
        _state == NetworkStatusState.unChanged) {
      return _data;
    }
    return null;
  }

  Error? getError() {
    if (_state == NetworkStatusState.error) return _error;
    return null;
  }

  static Widget asWidget(NetworkStatus status) {
    return SizedBox.square(
      dimension: 32,
      child: switch (status._state) {
        NetworkStatusState.loading => CircularProgressIndicator(),
        NetworkStatusState.unChanged ||
        NetworkStatusState.changed => Icon(Icons.cloud),
        NetworkStatusState.error => Icon(Icons.cloud_off),
      },
    );
  }

  NetworkStatus<newDataType> mapData<newDataType>(
    newDataType Function(dataType data) toNewData,
  ) {
    if (_data == null) {
      return NetworkStatus(_state, null, _error);
    }
    return NetworkStatus<newDataType>(_state, toNewData(_data), _error);
  }
}

class RequestResult<dataType> {
  final dataType data;
  final bool fromCache;
  final Future<NetworkStatus<dataType>> networkStatus;
  static const networkTimeout = Duration(seconds: 3);

  RequestResult(this.data, this.fromCache, this.networkStatus);

  RequestResult<newDataType> mapData<newDataType>(
    newDataType Function(dataType e) toNewData,
  ) {
    return RequestResult<newDataType>(
      toNewData(data),
      fromCache,
      networkStatus.then((status) => status.mapData(toNewData)),
    ).onError(() {});
  }

  RequestResult<dataType> onError(void Function() onError) {
    final newNetworkStatus = networkStatus
        .onError((e, _) {
          onError();
          return NetworkStatus<dataType>.error(e);
        })
        .catchError((e) {
          onError();
          return NetworkStatus<dataType>.error(e);
        })
        .then((status) {
          if (status.getState() == NetworkStatusState.error) {
            onError();
          }
          return status;
        })
        .timeout(networkTimeout);
    return RequestResult(data, fromCache, newNetworkStatus);
  }

  RequestResult<dataType> onChanged(void Function(dataType newData) onChanged) {
    final newNetworkStatus = networkStatus.then((status) {
      final data = status.getData();
      if (status.isChanged() && data != null) {
        onChanged(data);
      }
      return status;
    });

    return RequestResult(data, fromCache, newNetworkStatus);
  }

  RequestResult<dataType> onSuccess(
    void Function(NetworkStatus<dataType> networkStatusArg) onChanged,
  ) {
    final newNetworkStatus = networkStatus.then((status) {
      if (status.isSuccess()) {
        onChanged(status);
      }
      return status;
    });

    return RequestResult(data, fromCache, newNetworkStatus);
  }
}

class OpenTonicAPI {
  final String _serverUrl;
  late String _authToken;
  final String username;

  OpenTonicAPI(this._serverUrl, this.username, String password) {
    _authToken = base64UrlEncode(utf8.encode("$username:$password"));
  }

  static Future<OpenTonicAPI> fromSharedPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final serverUrl = prefs.getString("server-url")!;
      final username = prefs.getString("username")!;
      final password = prefs.getString("password")!;

      final openTonicAPI = OpenTonicAPI(serverUrl, username, password);
      return openTonicAPI;
    } catch (_) {
      throw Exception("Please set a server url, username and password");
    }
  }

  Future<bool> checkversion() async {
    late String version;
    try {
      version = (await _getRequest("version")).data;
    } catch (e) {
      version = "1.0.0";
    }

    return version == supportedOpentonicVersion;
  }

  Future<RequestResult<String>> _getRequest(
    String path, [
    bool? noCacheOption,
  ]) async {
    final noCache = noCacheOption ?? false;
    var data = await DefaultCacheManager().getFileFromCache(path);
    try {
      final responseFuture = http
          .get(
            Uri.parse("$_serverUrl/api/$path"),
            headers: {HttpHeaders.authorizationHeader: "Basic $_authToken"},
          )
          .timeout(Duration(seconds: 1));

      // If nothing in cache, wait for network
      if (noCache || data == null) {
        final response = await responseFuture;
        if (response.statusCode != 200) {
          throw Exception(
            "Failed to fetch $path: ${response.statusCode}, ${response.body}",
          );
        }

        DefaultCacheManager().putFile(path, response.bodyBytes, key: path);

        return RequestResult(
          response.body,
          false,
          Future.syncValue(NetworkStatus.changed(response.body)),
        );
      }

      String dataString = data.file.readAsStringSync();

      Future<NetworkStatus<String>> networkStatusFuture = responseFuture.then(
        (response) {
          if (response.statusCode != 200) {
            return NetworkStatus.error(
              "Statuscode:${response.statusCode}: ${response.body}",
            );
          }

          DefaultCacheManager().putFile(path, response.bodyBytes, key: path);

          return response.body == dataString
              ? NetworkStatus.unChanged(response.body)
              : NetworkStatus.changed(response.body);
        },
        onError: (e) {
          return NetworkStatus<String>.error(e);
        },
      );

      return RequestResult(dataString, true, networkStatusFuture);
    } catch (e) {
      return RequestResult("", true, Future.syncValue(NetworkStatus.error(e)));
    }
  }

  Future<dynamic> _postRequest(String path, Object? body) async {
    final response = http.post(
      Uri.parse("$_serverUrl/api/$path"),
      headers: {
        HttpHeaders.authorizationHeader: "Basic $_authToken",
        HttpHeaders.contentTypeHeader: "application/json",
      },
      body: jsonEncode(body),
    );
    return response;
  }

  Future<dynamic> _putRequest(String path, Object? body) async {
    final response = http.put(
      Uri.parse("$_serverUrl/api/$path"),
      headers: {
        HttpHeaders.authorizationHeader: "Basic $_authToken",
        HttpHeaders.contentTypeHeader: "application/json",
      },
      body: jsonEncode(body),
    );
    return response;
  }

  Future<dynamic> _deleteRequest(String path) async {
    final response = http.delete(
      Uri.parse("$_serverUrl/api/$path"),
      headers: {HttpHeaders.authorizationHeader: "Basic $_authToken"},
    );
    return response;
  }

  Future<RequestResult<List<OpenTonicList>>> getLists() async {
    try {
      final response = await _getRequest("lists");
      return response.mapData((data) {
        var strList = List.from(jsonDecode(data));
        return strList.map((str) => OpenTonicList.fromJson(str)).toList();
      });
    } catch (e) {
      throw Exception("Failed to fetch lists: $e");
    }
  }

  Future<OpenTonicList> createList(String listName) async {
    final response = await _postRequest("lists", {"name": listName});

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicList.fromJson(json);
    } else {
      throw Exception(
        "Failed to create list: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<RequestResult<OpenTonicList>> getList(int listId) async {
    try {
      final response = await _getRequest("lists/$listId");

      return response.mapData(
        (data) => OpenTonicList.fromJson(jsonDecode(data)),
      );
    } catch (e) {
      throw Exception("Failed to fetch list: $e");
    }
  }

  Future<OpenTonicList> updateList(
    int listId,
    String? listName,
    List<String>? users,
  ) async {
    final response = await _putRequest("lists/$listId", {
      "name": listName,
      "users": users,
    });

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicList.fromJson(json);
    } else {
      throw Exception(
        "Failed to update list: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<int> deleteList(int listId) async {
    final response = await _deleteRequest("lists/$listId");

    if (response.statusCode == 200) {
      return int.parse(response.body);
    } else {
      throw Exception(
        "Failed to delete list: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<RequestResult<List<OpenTonicListItem>>> getListItems(
    int listId,
  ) async {
    try {
      final response = await _getRequest("lists/$listId/items");
      return response.mapData((data) {
        var strList = List.from(jsonDecode(data));
        return strList.map((str) => OpenTonicListItem.fromJson(str)).toList();
      });
    } catch (e) {
      throw Exception("Failed to fetch listItems: $e");
    }
  }

  Future<OpenTonicListItem> createListItem(
    int listId,
    String listItemName,
  ) async {
    final response = await _postRequest("lists/$listId/items", {
      "name": listItemName,
    });

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicListItem.fromJson(json);
    } else {
      throw Exception(
        "Failed to create list item: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<RequestResult<OpenTonicListItem>> getListItem(
    int listId,
    int listItemId,
  ) async {
    try {
      final response = await _getRequest("lists/$listId/items/$listItemId");
      return response.mapData(
        (data) => OpenTonicListItem.fromJson(jsonDecode(data)),
      );
    } catch (e) {
      throw Exception("Failed to fetch listItem: $e");
    }
  }

  Future<OpenTonicListItem> updateListItem(
    int listId,
    int listItemId,
    bool checked,
  ) async {
    final response = await _putRequest("lists/$listId/items/$listItemId", {
      "checked": checked,
    });

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicListItem.fromJson(json);
    } else {
      throw Exception(
        "Failed to update listItem: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<int> deleteListItem(int listId, int listItemId) async {
    final response = await _deleteRequest("lists/$listId/items/$listItemId");

    if (response.statusCode == 200) {
      return int.parse(response.body);
    } else {
      throw Exception(
        "Failed to delete listItem: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<RequestResult<List<OpenTonicProduct>>> queryProducts(
    int listId,
    String query,
  ) async {
    try {
      final response = await _getRequest("lists/$listId/products?q=$query");
      return response.mapData((data) {
        var strList = List.from(jsonDecode(data));
        return strList.map((str) => OpenTonicProduct.fromJson(str)).toList();
      });
    } catch (e) {
      throw Exception("Failed to query products: $e");
    }
  }

  Future<RequestResult<List<OpenTonicProduct>>> getProducts(int listId) async {
    try {
      final response = await _getRequest("lists/$listId/products");
      return response.mapData((data) {
        var strList = List.from(jsonDecode(data));
        return strList.map((str) => OpenTonicProduct.fromJson(str)).toList();
      });
    } catch (e) {
      throw Exception("Failed to fetch products: $e");
    }
  }

  Future<RequestResult<OpenTonicProduct>> getProduct(
    int listId,
    int productId,
  ) async {
    try {
      final response = await _getRequest("lists/$listId/products/$productId");
      return response.mapData(
        (data) => OpenTonicProduct.fromJson(jsonDecode(data)),
      );
    } catch (e) {
      throw Exception("Failed to fetch product: $e");
    }
  }

  Future<OpenTonicProduct> updateProduct(
    int listId,
    int productId,
    String? name,
    int? categoryId,
  ) async {
    final response = await _putRequest("lists/$listId/products/$productId", {
      "name": name,
      "category_id": categoryId,
    });

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicProduct.fromJson(json);
    } else {
      throw Exception(
        "Failed to update product: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<int> deleteProduct(int listId, int productId) async {
    final response = await _deleteRequest("lists/$listId/products/$productId");

    if (response.statusCode == 200) {
      return int.parse(response.body);
    } else {
      throw Exception(
        "Failed to delete product: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<RequestResult<List<OpenTonicCategory>>> getCategories(
    int listId,
  ) async {
    try {
      final response = await _getRequest("lists/$listId/categories");
      return response.mapData((data) {
        var strList = List.from(jsonDecode(data));
        return strList.map((str) => OpenTonicCategory.fromJson(str)).toList();
      });
    } catch (e) {
      throw Exception("Failed to fetch categories: $e");
    }
  }

  Future<RequestResult<OpenTonicCategory>> getCategory(
    int listId,
    int categoryId,
  ) async {
    try {
      final response = await _getRequest(
        "lists/$listId/categories/$categoryId",
      );
      return response.mapData(
        (data) => OpenTonicCategory.fromJson(jsonDecode(data)),
      );
    } catch (e) {
      throw Exception("Failed to fetch category: $e");
    }
  }

  Future<OpenTonicCategory> createCategory(
    int listId,
    String name,
    String? iconId,
  ) async {
    final response = await _postRequest("lists/$listId/categories", {
      "name": name,
      "icon_id": iconId,
    });

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicCategory.fromJson(json);
    } else {
      throw Exception(
        "Failed to create category: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<OpenTonicCategory> updateCategory(
    int listId,
    int categoryId,
    String? name,
    String? iconId,
    int? orderIndex,
  ) async {
    final response = await _putRequest("lists/$listId/categories/$categoryId", {
      "name": name,
      "icon_id": iconId,
      "order_index": orderIndex,
    });

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return OpenTonicCategory.fromJson(json);
    } else {
      throw Exception(
        "Failed to update category: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<int> deleteCategory(int listId, int categoryId) async {
    final response = await _deleteRequest(
      "lists/$listId/categories/$categoryId",
    );

    if (response.statusCode == 200) {
      return int.parse(response.body);
    } else {
      throw Exception(
        "Failed to delete category: ${response.statusCode}, ${response.body}",
      );
    }
  }

  Future<String> getIcon(String iconId) async {
    final url = "$_serverUrl/static/icons/$iconId";
    final headers = {HttpHeaders.authorizationHeader: "Basic $_authToken"};
    try {
      final fileFuture = DefaultCacheManager()
          .getSingleFile(url, key: iconId, headers: headers)
          .timeout(RequestResult.networkTimeout);
      final file = await fileFuture;
      return file.readAsStringSync();
    } catch (e) {
      throw Exception("Failed to get icon: $e, $iconId,$url");
    }
  }
}
