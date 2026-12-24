import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/page.dart';

class PrescriptionScreen extends ConsumerWidget {
  const PrescriptionScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => const AppPage(title: 'Prescription');
}
