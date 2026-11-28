import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import '../models/cutoff_estimate.dart';
import 'cutoff_analyzer.dart';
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
  Future<CutoffEstimate> estimateCutoff(AudioFileInfo info,
      {void Function(double)? onProgress}) async {
    final starts = CutoffAnalyzer.sectionStarts(info.durationMs);
    if (starts.isEmpty) {
      return const CutoffEstimate(
          reason:
              'Audio terlalu pendek (minimal 8 detik) atau durasi tidak diketahui.');
    }
    final rate = info.sampleRateHz;
    final channels = info.channels;
    if (rate < 8000 || rate > 192000 || channels < 1 || channels > 8) {
      return const CutoffEstimate(
          reason:
              'Sample rate atau jumlah channel belum didukung untuk analisis cutoff.');
    }
    final sections = <CutoffSection>[];
    onProgress?.call(0);
    try {
      for (final start in starts) {
        final result = await _runProcess(ffmpegBinary,
            FfmpegCommandBuilder.buildPcmSampleArgs(info.path, start),
            stdoutEncoding: null, stderrEncoding: utf8);
        if (result.exitCode != 0) {
          return CutoffEstimate(
              reason: 'FFmpeg gagal membaca sampel PCM: ${result.stderr}');
        }
        final bytes = Uint8List.fromList(result.stdout as List<int>);
        sections.add(await _analyzePcm(bytes, rate, channels));
        onProgress?.call(sections.length / starts.length);
      }
      return CutoffAnalyzer.summarize(sections);
    } on ProcessException {
      return const CutoffEstimate(
          reason:
              'FFmpeg tidak dapat dijalankan. Periksa instalasi dan PATH FFmpeg.');
    }
  }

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
    final result = await _runProcess(
      ffmpegBinary,
      args,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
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
    final result = await _runProcess(
      ffmpegBinary,
      args,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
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

Future<CutoffSection> _analyzePcm(Uint8List bytes, int rate, int channels) =>
    Isolate.run(() => CutoffAnalyzer.analyzeSection(bytes, rate, channels));
