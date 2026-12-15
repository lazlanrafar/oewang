import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/data/dto/currency_catalog.dart';
import 'package:oewang/domain/models/currency.dart';

/// IMG_2259 — full-screen picker. Pops the chosen [CurrencyInfo] via
/// `Navigator.pop(...)`.
class CurrencyPickerScreen extends StatefulWidget {
  const CurrencyPickerScreen({super.key});

  @override
  State<CurrencyPickerScreen> createState() => _CurrencyPickerScreenState();
}

class _CurrencyPickerScreenState extends State<CurrencyPickerScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final filtered = CurrencyCatalog.search(_query);
    final grouped = CurrencyCatalog.groupByLetter(filtered);

    return Scaffold(
      appBar: const PageAppBar(title: 'Currency Setting'),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Input(
                variant: InputVariant.filled,
                leadingIcon: CupertinoIcons.search,
                hintText: 'Search',
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final entry in grouped.entries) ...[
                    // Money Manager's letter header: the panel shade between
                    // its lines.
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: palette.panelShade,
                        border: Border(
                          bottom: BorderSide(color: palette.panelLine),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Text(
                        entry.key,
                        style: OewangFonts.sans(
                          color: palette.mutedForeground,
                          fontSize: OewangFonts.small,
                        ),
                      ),
                    ),
                    for (final c in entry.value)
                      InkWell(
                        onTap: () => Navigator.of(context).pop(c),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: palette.panelLine),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  c.displayLabel,
                                  style: OewangFonts.sans(
                                    color: palette.foreground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
