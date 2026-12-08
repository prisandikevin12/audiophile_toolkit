import '../models/peq_models.dart';

/// Parser and serializer for Equalizer APO / AutoEQ / Squiglink `.txt` files.
class PeqApoCodec {
  static final _preampRegex = RegExp(
    r'^preamp\s*:\s*([+-]?\d+(?:[.,]\d+)?)\s*(?:db)?$',
    caseSensitive: false,
  );

  static final _filterPrefixRegex = RegExp(
    r'^filter(?:\s+\d+)?\s*:\s*(.+)$',
    caseSensitive: false,
  );

  static final _fcRegex = RegExp(
    r'\bfc\s+([+-]?\d+(?:[.,]\d+)?)(?:\s*hz)?\b',
    caseSensitive: false,
  );

  static final _gainRegex = RegExp(
    r'\bgain\s+([+-]?\d+(?:[.,]\d+)?)(?:\s*db)?\b',
    caseSensitive: false,
  );

  static final _qRegex = RegExp(
    r'\bq\s+([+-]?\d+(?:[.,]\d+)?)\b',
    caseSensitive: false,
  );

  static PeqImportResult parse(String rawText) {
    final cleaned = rawText.startsWith('\uFEFF')
        ? rawText.substring(1)
        : rawText;
    final lines = cleaned.split(RegExp(r'\r?\n'));

    var preampDb = 0.0;
    final bands = <PeqBand>[];
    final warnings = <String>[];
    var parsedFilterLines = 0;

    for (var i = 0; i < lines.length; i++) {
      final lineNumber = i + 1;
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('#') ||
          trimmed.startsWith(';')) {
        continue;
      }

      // Strip inline trailing comments after `#`.
      final commentIdx = trimmed.indexOf('#');
      final line =
          (commentIdx >= 0 ? trimmed.substring(0, commentIdx) : trimmed).trim();
      if (line.isEmpty) continue;

      if (line.toLowerCase().startsWith('preamp')) {
        final match = _preampRegex.firstMatch(line);
        if (match == null) {
          warnings.add(
            'Baris $lineNumber: format Preamp tidak valid ("$line").',
          );
          continue;
        }
        final value = _parseDecimal(match.group(1)!);
        if (value == null || !value.isFinite) {
          warnings.add('Baris $lineNumber: nilai Preamp tidak valid.');
          continue;
        }
        preampDb = value;
        continue;
      }

      final filterMatch = _filterPrefixRegex.firstMatch(line);
      if (filterMatch != null) {
        final body = filterMatch.group(1)!.trim();
        final tokens = body.split(RegExp(r'\s+'));
        if (tokens.isEmpty) {
          warnings.add('Baris $lineNumber: definisi Filter kosong.');
          continue;
        }

        var cursor = 0;
        var enabled = true;
        final firstUpper = tokens[0].toUpperCase();
        if (firstUpper == 'ON' || firstUpper == 'OFF') {
          enabled = firstUpper == 'ON';
          cursor = 1;
        }

        if (cursor >= tokens.length) {
          warnings.add('Baris $lineNumber: tipe filter tidak ditemukan.');
          continue;
        }

        final rawType = tokens[cursor].toUpperCase();
        if (rawType == 'NONE') {
          // Peace / Equalizer APO empty placeholder slot.
          continue;
        }

        final type = switch (rawType) {
          'PK' || 'PEQ' => PeqFilterType.pk,
          'LSC' || 'LS' => PeqFilterType.lsc,
          'HSC' || 'HS' => PeqFilterType.hsc,
          _ => null,
        };
        if (type == null) {
          warnings.add(
            'Baris $lineNumber: tipe filter "$rawType" belum didukung dan dilewati.',
          );
          continue;
        }

        final restBody = tokens.skip(cursor + 1).join(' ');
        final fcMatch = _fcRegex.firstMatch(restBody);
        final gainMatch = _gainRegex.firstMatch(restBody);
        final qMatch = _qRegex.firstMatch(restBody);

        if (fcMatch == null || gainMatch == null) {
          warnings.add(
            'Baris $lineNumber: Fc atau Gain tidak lengkap pada Filter ("$line").',
          );
          continue;
        }

        final fc = _parseDecimal(fcMatch.group(1)!);
        final gain = _parseDecimal(gainMatch.group(1)!);
        if (fc == null ||
            gain == null ||
            fc < PeqBand.minFrequencyHz ||
            fc > PeqBand.maxFrequencyHz) {
          warnings.add(
            'Baris $lineNumber: nilai Fc/Gain di luar rentang yang didukung.',
          );
          continue;
        }

        double? q;
        if (qMatch != null) {
          q = _parseDecimal(qMatch.group(1)!);
        } else if (type == PeqFilterType.lsc || type == PeqFilterType.hsc) {
          q = PeqBand.defaultShelfQ;
        }

        if (q == null || q < PeqBand.minQ || q > PeqBand.maxQ) {
          warnings.add(
            'Baris $lineNumber: nilai Q tidak ada atau di luar rentang (${PeqBand.minQ}-${PeqBand.maxQ}).',
          );
          continue;
        }

        parsedFilterLines++;
        bands.add(
          PeqBand(
            id: 'band_${bands.length + 1}',
            enabled: enabled,
            type: type,
            frequencyHz: fc,
            gainDb: gain.clamp(PeqBand.minGainDb, PeqBand.maxGainDb),
            q: q,
          ),
        );
        continue;
      }

      warnings.add(
        'Baris $lineNumber: direktif belum didukung dan dilewati ("$line").',
      );
    }

    return PeqImportResult(
      preampDb: preampDb,
      bands: List<PeqBand>.unmodifiable(bands),
      warnings: List<String>.unmodifiable(warnings),
      parsedFilterLines: parsedFilterLines,
    );
  }

  static String serialize(PeqProfile profile) {
    final lines = <String>[
      'Preamp: ${_formatNum(profile.preampDb, minDecimals: 1, maxDecimals: 2)} dB',
    ];
    for (var i = 0; i < profile.bands.length; i++) {
      final band = profile.bands[i];
      final status = band.enabled ? 'ON' : 'OFF';
      final fc = _formatNum(band.frequencyHz, minDecimals: 0, maxDecimals: 2);
      final gain = _formatNum(band.gainDb, minDecimals: 1, maxDecimals: 2);
      final q = _formatNum(band.q, minDecimals: 2, maxDecimals: 4);
      lines.add(
        'Filter ${i + 1}: $status ${band.type.apoCode} Fc $fc Hz Gain $gain dB Q $q',
      );
    }
    return '${lines.join('\n')}\n';
  }

  static double? _parseDecimal(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  static String _formatNum(
    double value, {
    required int minDecimals,
    required int maxDecimals,
  }) {
    var text = value.toStringAsFixed(maxDecimals);
    if (text.contains('.')) {
      while (text.endsWith('0')) {
        final afterDot = text.length - text.indexOf('.') - 1;
        if (afterDot <= minDecimals) break;
        text = text.substring(0, text.length - 1);
      }
      if (text.endsWith('.')) {
        text = text.substring(0, text.length - 1);
      }
    }
    if (text == '-0' || text == '-0.0' || text == '-0.00') {
      return minDecimals == 0 ? '0' : '0.${'0' * minDecimals}';
    }
    return text;
  }
}
