import 'dart:convert';
import 'dart:io';
import '../models/audio_file_info.dart';
import 'audio_engine_service.dart';

typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  Encoding? stdoutEncoding,
  Encoding? stderrEncoding,
});

class DesktopAudioEngineService implements AudioEngineService {
  DesktopAudioEngineService({
    this.ffmpegBinary = 'ffmpeg',
    this.ffprobeBinary = 'ffprobe',
    ProcessRunner? runProcess,
  }) : _runProcess = runProcess ?? Process.run;

  final String ffmpegBinary;
  final String ffprobeBinary;
  final ProcessRunner _runProcess;

  @override
  Future<bool> isAvailable() async {
    try {
      final res = await Process.run(ffprobeBinary, ['-version']);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async {
    final result = await _runProcess(
        ffprobeBinary,
        [
          '-v',
          'quiet',
          '-print_format',
          'json',
          '-show_format',
          '-show_streams',
          filePath,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8);

    if (result.exitCode != 0) {
      throw ProcessException(
        ffprobeBinary,
        [filePath],
        '${result.stderr}',
        result.exitCode,
      );
    }

    return FfprobeParser.parse(filePath, '${result.stdout}');
  }

  @override
  Future<String> generateSpectrogram(
    String inputPath,
    String outputImagePath,
  ) async {
    final args = FfmpegCommandBuilder.buildSpectrogramArgs(
      inputPath: inputPath,
      outputImagePath: outputImagePath,
    );
    final result = await Process.run(ffmpegBinary, args);
    if (result.exitCode != 0) {
      throw ProcessException(
        ffmpegBinary,
        args,
        '${result.stderr}',
        result.exitCode,
      );
    }
    return outputImagePath;
  }

  @override
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
  }) async {
    final args = FfmpegCommandBuilder.buildConvertArgs(
      inputPath: inputPath,
      outputPath: outputPath,
      format: format,
      overrideTags: overrideTags,
      overwrite: overwrite,
    );
    final result = await Process.run(ffmpegBinary, args);
    if (result.exitCode != 0) {
      throw ProcessException(
        ffmpegBinary,
        args,
        '${result.stderr}',
        result.exitCode,
      );
    }
  }
}
