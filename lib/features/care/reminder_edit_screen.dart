import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/page.dart';

class ReminderEditScreen extends ConsumerWidget {
  const ReminderEditScreen({super.key, this.id});

  /// Null when creating a new one.
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => const AppPage(title: 'Reminder');
}
