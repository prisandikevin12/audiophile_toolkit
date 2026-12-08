import 'dart:io';
import 'package:audiophile_toolkit/core/models/gear_models.dart';
import 'package:audiophile_toolkit/core/services/gear_catalog_service.dart';
import 'package:audiophile_toolkit/core/services/rig_pairing_advisor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'built-in gear_catalog.json has valid schema, unique IDs, sane specs, and strict specSource',
    () async {
      final file = File('assets/data/gear_catalog.json');
      expect(await file.exists(), isTrue);

      final raw = await file.readAsString();
      final items = GearCatalogService.parseCatalogJson(raw);

      expect(items.length, greaterThanOrEqualTo(110));

      final seenIds = <String>{};
      final categoryCounts = <GearCategory, int>{
        for (final c in GearCategory.values) c: 0,
      };

      for (final item in items) {
        expect(
          item.id.trim().isNotEmpty,
          isTrue,
          reason: 'Empty ID in catalog',
        );
        expect(
          seenIds.add(item.id),
          isTrue,
          reason: 'Duplicate ID in catalog: ${item.id}',
        );
        expect(item.brand.trim().isNotEmpty, isTrue, reason: item.id);
        expect(item.model.trim().isNotEmpty, isTrue, reason: item.id);
        expect(item.isCustom, isFalse, reason: item.id);

        categoryCounts[item.category] =
            (categoryCounts[item.category] ?? 0) + 1;

        if (item.hasAnyNumericElectricalSpec) {
          expect(
            item.specSource?.trim().isNotEmpty ?? false,
            isTrue,
            reason: '${item.id} has numeric specs but lacks specSource',
          );
        }

        switch (item.category) {
          case GearCategory.transducer:
            final t = item.transducerSpecs;
            expect(t, isNotNull, reason: item.id);
            if (t!.impedanceOhm != null) {
              expect(
                t.impedanceOhm!,
                inInclusiveRange(1.0, 1000.0),
                reason: item.id,
              );
            }
            if (t.sensitivityDbPerMw != null) {
              expect(
                t.sensitivityDbPerMw!,
                inInclusiveRange(70.0, 135.0),
                reason: item.id,
              );
            }
            if (t.sensitivityDbPerVrms != null) {
              expect(
                t.sensitivityDbPerVrms!,
                inInclusiveRange(80.0, 145.0),
                reason: item.id,
              );
            }
          case GearCategory.dacAmp:
            final d = item.dacAmpSpecs;
            expect(d, isNotNull, reason: item.id);
            expect(d!.outputs.isNotEmpty, isTrue, reason: item.id);
            for (final out in d.outputs) {
              if (out.outputImpedanceOhm != null) {
                expect(
                  out.outputImpedanceOhm!,
                  inInclusiveRange(0.0, 150.0),
                  reason: item.id,
                );
              }
              if (out.maxPowerMwAt32Ohm != null) {
                expect(
                  out.maxPowerMwAt32Ohm!,
                  inInclusiveRange(1.0, 20000.0),
                  reason: item.id,
                );
              }
              if (out.maxPowerMwAt300Ohm != null) {
                expect(
                  out.maxPowerMwAt300Ohm!,
                  inInclusiveRange(0.5, 5000.0),
                  reason: item.id,
                );
              }
              if (out.maxVoltageVrms != null) {
                expect(
                  out.maxVoltageVrms!,
                  inInclusiveRange(0.1, 30.0),
                  reason: item.id,
                );
              }
            }
          case GearCategory.cable:
            final c = item.cableSpecs;
            expect(c, isNotNull, reason: item.id);
            final combinedText =
                '${item.notes ?? ''} ${c!.ergonomics.join(' ')}'.toLowerCase();
            expect(combinedText, isNot(contains('suara lebih')));
            expect(combinedText, isNot(contains('menambah bass')));
            expect(combinedText, isNot(contains('memperluas soundstage')));
          case GearCategory.eartipFilter:
            expect(item.eartipFilterSpecs, isNotNull, reason: item.id);
        }
      }

      for (final category in GearCategory.values) {
        expect(
          categoryCounts[category],
          greaterThanOrEqualTo(10),
          reason: 'Category $category underpopulated',
        );
      }
    },
  );

  test(
    'every item in built-in catalog audits cleanly via RigPairingAdvisor',
    () async {
      final items = GearCatalogService.parseCatalogJson(
        await File('assets/data/gear_catalog.json').readAsString(),
      );
      const advisor = RigPairingAdvisor();

      final sampleDac = items.firstWhere(
        (i) => i.category == GearCategory.dacAmp,
      );
      final sampleTransducer = items.firstWhere(
        (i) => i.category == GearCategory.transducer,
      );

      for (final item in items) {
        final report = switch (item.category) {
          GearCategory.transducer => advisor.audit(
            dacAmp: sampleDac,
            transducer: item,
          ),
          GearCategory.dacAmp => advisor.audit(
            dacAmp: item,
            transducer: sampleTransducer,
          ),
          GearCategory.cable => advisor.audit(
            dacAmp: sampleDac,
            cable: item,
            transducer: sampleTransducer,
          ),
          GearCategory.eartipFilter => advisor.audit(
            dacAmp: sampleDac,
            transducer: sampleTransducer,
            eartipFilter: item,
          ),
        };
        expect(report.findings.length, 6, reason: item.id);
        expect(advisor.formatRigSummary(report), isNotEmpty, reason: item.id);
      }
    },
  );
}
