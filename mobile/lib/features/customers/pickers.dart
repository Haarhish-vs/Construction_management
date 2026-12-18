import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/errors/api_exception.dart';
import '../../core/widgets/app_loader.dart';

/// A searchable list in a bottom sheet. Returns the one tapped.
Future<T?> pickFrom<T>(
  BuildContext context, {
  required String title,
  required Future<List<T>> Function(String search) find,
  required String Function(T item) name,
  required String Function(T item) detail,
}) {
  // Otherwise the keyboard comes back when the list closes.
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (context) => _Picker<T>(title: title, find: find, name: name, detail: detail),
  );
}

class _Picker<T> extends StatefulWidget {
  const _Picker({required this.title, required this.find, required this.name, required this.detail});

  final String title;
  final Future<List<T>> Function(String search) find;
  final String Function(T item) name, detail;

  @override
  State<_Picker<T>> createState() => _PickerState<T>();
}

class _PickerState<T> extends State<_Picker<T>> {
  late Future<List<T>> _found = widget.find('');
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () {
      // A block body: setState must not be handed the future.
      setState(() {
        _found = widget.find(text.trim());
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: 460,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search)),
                onChanged: _typed,
              ),
            ),
            Expanded(
              child: FutureBuilder(
                future: _found,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    return Center(child: Text(error is ApiException ? error.message : 'The list could not be read.'));
                  }
                  final items = snapshot.data;
                  if (items == null || snapshot.connectionState == ConnectionState.waiting) return const AppLoader();
                  if (items.isEmpty) return const Center(child: Text('Nothing to choose.'));
                  return ListView(
                    children: [
                      for (final item in items)
                        ListTile(
                          title: Text(widget.name(item)),
                          subtitle: Text(widget.detail(item)),
                          onTap: () => Navigator.pop(context, item),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks before a change that moves or hides something.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  String dismiss = 'Cancel',
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(dismiss)),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    ),
  );
  return answer ?? false;
}
