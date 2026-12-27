import 'dart:convert';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';

const supportedOpentonicVersion = "1.0.0";

enum NetworkStatus { error, changed, unChanged, loading }

bool networkStatusIsSuccess(NetworkStatus networkStatus) {
  return networkStatus == NetworkStatus.changed ||
      networkStatus == NetworkStatus.unChanged;
}

Widget networkStatusWidget(NetworkStatus networkStatus) {
  return SizedBox.square(
    dimension: 32,
    child: switch (networkStatus) {
      NetworkStatus.loading => CircularProgressIndicator(),
      NetworkStatus.unChanged || NetworkStatus.changed => Icon(Icons.cloud),
      NetworkStatus.error => Icon(Icons.cloud_off),
    },
  );
}

class RequestResult<dataType> {
  final dataType data;
  final bool fromCache;
  final Future<NetworkStatus> networkStatus;

  RequestResult(this.data, this.fromCache, this.networkStatus);

  RequestResult<newDataType> mapData<newDataType>(
    newDataType Function(dynamic e) toNewData,
  ) {
    return RequestResult(toNewData(data), fromCache, networkStatus);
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
    final serverUrl = prefs.getString("server-url")!;
    final username = prefs.getString("username")!;
    final password = prefs.getString("password")!;

    final openTonicAPI = OpenTonicAPI(serverUrl, username, password);

    late String version;
    try {
      version = (await openTonicAPI._getRequest("version")).data;
    } catch (e) {
      version = "1.0.0";
    }

    if (version != supportedOpentonicVersion) {
      throw Exception(
        """Unsupported Opentonic Version. Please make sure both the server and the app are updated.
        Server version: $version != Supported version: $supportedOpentonicVersion""",
      );
    }

    return openTonicAPI;
  }

  Future<RequestResult<String>> _getRequest(
    String path, [
    bool? noCacheOption,
  ]) async {
    final noCache = noCacheOption ?? false;
    var data = await DefaultCacheManager().getFileFromCache(path);
    final responseFuture = http.get(
      Uri.parse("$_serverUrl/api/$path"),
      headers: {HttpHeaders.authorizationHeader: "Basic $_authToken"},
    );

    Future<NetworkStatus> networkStatusFuture = responseFuture
        .then((response) {
          if (response.statusCode != 200) return NetworkStatus.error;

          DefaultCacheManager().putFile(path, response.bodyBytes, key: path);

          if (data == null) return NetworkStatus.unChanged;

          return response.body == data.file.toString()
              ? NetworkStatus.unChanged
              : NetworkStatus.changed;
        })
        .catchError((_) => NetworkStatus.error)
        .timeout(Duration(seconds: 3), onTimeout: () => NetworkStatus.error);

    if (data != null && !noCache) {
      return RequestResult(
        data.file.readAsStringSync(),
        true,
        networkStatusFuture,
      );
    }

    final response = await responseFuture;

    if (response.statusCode != 200) {
      throw Exception(
        "Failed to fetch $path: ${response.statusCode}, ${response.body}",
      );
    }

    return RequestResult(response.body, false, networkStatusFuture);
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
      final file = await DefaultCacheManager().getSingleFile(
        url,
        headers: headers,
      );
      return await file.readAsString();
    } catch (e) {
      throw Exception("Failed to get icon: $e, $iconId,$url");
    }
  }
}
