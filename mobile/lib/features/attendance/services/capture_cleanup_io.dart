import 'dart:io';

Future<void> deleteCapture(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    /* OS cache may already be cleared. */
  }
}
