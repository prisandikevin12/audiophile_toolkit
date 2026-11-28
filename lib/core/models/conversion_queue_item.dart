import 'package:path/path.dart' as p;
import 'audio_file_info.dart';

enum BatchItemStatus {
  pending,
  converting,
  done,
  skipped,
  failed,
}

enum ExistingFilePolicy {
  skip,
  autoRename,
}

class ConversionQueueItem {
  const ConversionQueueItem({
    required this.sourcePath,
    this.info,
    this.status = BatchItemStatus.pending,
    this.outputPath,
    this.message,
  });

  final String sourcePath;
  final AudioFileInfo? info;
  final BatchItemStatus status;
  final String? outputPath;
  final String? message;

  String get fileName => p.basename(sourcePath);

  bool get isLossy => info != null && !info!.isLosslessCodec;

  ConversionQueueItem copyWith({
    AudioFileInfo? info,
    BatchItemStatus? status,
    String? outputPath,
    String? message,
    bool clearOutputPath = false,
    bool clearMessage = false,
  }) {
    return ConversionQueueItem(
      sourcePath: sourcePath,
      info: info ?? this.info,
      status: status ?? this.status,
      outputPath: clearOutputPath ? null : (outputPath ?? this.outputPath),
      message: clearMessage ? null : (message ?? this.message),
    );
  }
}
