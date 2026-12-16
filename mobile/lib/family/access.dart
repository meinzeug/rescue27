import 'package:flutter/material.dart';
import 'controller.dart';
import 'view.dart';

class FamilyAccess extends InheritedWidget {
  const FamilyAccess({super.key, required this.family, required super.child});
  final FamilyController? family;
  @override
  bool updateShouldNotify(FamilyAccess oldWidget) => family != oldWidget.family;
}

class FamilyLink extends StatelessWidget {
  const FamilyLink({super.key});
  @override
  Widget build(BuildContext context) {
    final family = context
        .dependOnInheritedWidgetOfExactType<FamilyAccess>()
        ?.family;
    if (family == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: const Color(0xffe6efe6),
        borderRadius: BorderRadius.circular(17),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
          leading: const Icon(
            Icons.groups_outlined,
            color: Color(0xff144036),
            size: 28,
          ),
          title: const Text(
            'Familienverbund',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: Color(0xff144036),
            ),
          ),
          subtitle: const Text(
            'Vorräte teilen und gemeinsam planen',
            style: TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => FamilyPage(family)),
          ),
        ),
      ),
    );
  }
}
