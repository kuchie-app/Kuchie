import "package:http/http.dart" show MultipartFile;

export "package:http/http.dart" show MultipartFile;

MultipartFile fileFromJson(dynamic data) {
  return data as MultipartFile;
}

dynamic fileToJson(MultipartFile data) {
  return data;
}

dynamic longStringToJson(String data) {
  return data;
}

String longStringFromJson(dynamic data) {
  return data.toString();
}

dynamic cursorToJson(int data) {
  // Suwayomi's Cursor scalar must be sent as a GraphQL string.
  return data.toString();
}

int cursorFromJson(dynamic data) {
  return int.tryParse(data as String) ?? 0;
}
