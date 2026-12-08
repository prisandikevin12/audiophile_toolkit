import 'dart:io';
import 'package:path/path.dart' as p;

class OutputFileService {
  const OutputFileService();

  Future<bool> exists(String path) => File(path).exists();

  Future<bool> isSameFile(String source, String output) async {
    if (p.equals(
      p.normalize(p.absolute(source)),
      p.normalize(p.absolute(output)),
    )) {
      return true;
    }
    if (await File(source).exists() && await File(output).exists()) {
      return FileSystemEntity.identical(source, output);
    }
    return false;
  }

  Future<void> reveal(String path) async {
    if (!await exists(path)) {
      throw const FileSystemException('File hasil tidak ditemukan.');
    }
    final absolutePath = p.normalize(p.absolute(path));
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [
        '/select,',
        absolutePath,
      ], mode: ProcessStartMode.detached);
    } else if (Platform.isMacOS) {
      await Process.start('open', [
        '-R',
        absolutePath,
      ], mode: ProcessStartMode.detached);
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [
        p.dirname(absolutePath),
      ], mode: ProcessStartMode.detached);
    } else {
      throw UnsupportedError('Buka lokasi file hanya tersedia di desktop.');
    }
  }

  Future<void> openDirectory(String directoryPath) async {
    if (!await Directory(directoryPath).exists()) {
      throw const FileSystemException('Folder output tidak ditemukan.');
    }
    final absolutePath = p.normalize(p.absolute(directoryPath));
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [
        absolutePath,
      ], mode: ProcessStartMode.detached);
    } else if (Platform.isMacOS) {
      await Process.start('open', [
        absolutePath,
      ], mode: ProcessStartMode.detached);
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [
        absolutePath,
      ], mode: ProcessStartMode.detached);
    } else {
      throw UnsupportedError('Buka folder output hanya tersedia di desktop.');
    }
  }
}
