import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaSearchField extends StatelessWidget {
  const VaktijaSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.focusNode,
    this.onChanged,
    this.onClear,
    this.clearLabel,
  }) : assert(onClear == null || clearLabel != null);

  final TextEditingController controller;
  final String hintText;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final String? clearLabel;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color),
    );

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        autocorrect: false,
        enableSuggestions: false,
        style: TextStyle(fontSize: 16, color: colors.text),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(fontSize: 16, color: colors.secondary),
          prefixIcon: const Icon(Icons.search_rounded, size: 24),
          prefixIconColor: colors.secondary,
          suffixIcon: onClear == null || controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: clearLabel,
                  onPressed: onClear,
                  icon: Icon(Icons.close_rounded, color: colors.secondary),
                ),
          filled: true,
          fillColor: colors.panel,
          enabledBorder: border(colors.border),
          focusedBorder: border(colors.gold),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 14,
            horizontal: 12,
          ),
        ),
        onChanged: onChanged,
      ),
    );
  }
}
