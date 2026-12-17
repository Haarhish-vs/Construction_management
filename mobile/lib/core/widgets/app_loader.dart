import 'package:flutter/material.dart';

class AppLoader extends StatelessWidget {
  const AppLoader({super.key, this.label = 'Loading'});

  final String label;

  @override
  Widget build(BuildContext context) => Center(child: CircularProgressIndicator(semanticsLabel: label));
}
