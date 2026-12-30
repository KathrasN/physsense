import 'package:material_ui/material_ui.dart';

import '../../core/models/quantity.dart';
import '../theme/app_theme.dart';

String provenanceLabel(ProvenanceTier tier) => switch (tier) {
  ProvenanceTier.onDeviceHardware => 'On-device sensor',
  ProvenanceTier.platformProxy => 'Phone estimate',
  ProvenanceTier.externalApi => 'External API',
};

/// Says where a value comes from. Icon and text, so colour is never the only
/// cue.
class ProvenanceBadge extends StatelessWidget {
  const ProvenanceBadge({super.key, required this.tier});
  final ProvenanceTier tier;

  @override
  Widget build(BuildContext context) {
    final color = context.provenanceColor(tier);
    return Semantics(
      label: 'Source: ${provenanceLabel(tier)}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            switch (tier) {
              ProvenanceTier.onDeviceHardware => Icons.memory,
              ProvenanceTier.platformProxy => Icons.functions,
              ProvenanceTier.externalApi => Icons.cloud_outlined,
            },
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              provenanceLabel(tier),
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
