import 'package:gold_core/gold_core.dart' show tx;
import 'package:material_ui/material_ui.dart';

/// Password [TextField] with a small eye button at the end of the field
/// (the left side in RTL) to show / hide the text. Hidden by default.
/// Everything else is passed straight to the [TextField], so it keeps the
/// look of the field it replaces.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.focusNode,
    this.decoration = const InputDecoration(),
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.toggleKey,
    this.fieldKey,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final InputDecoration decoration;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  /// Key of the eye button (tests).
  final Key? toggleKey;

  /// Key of the inner [TextField].
  final Key? fieldKey;

  static String get showLabel => tx('إظهار كلمة السر', 'إظهار كلمة المرور');
  static String get hideLabel => tx('إخفاء كلمة السر', 'إخفاء كلمة المرور');

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final label = _visible ? PasswordField.hideLabel : PasswordField.showLabel;
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: widget.autofillHints,
      textDirection: TextDirection.ltr,
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      decoration: widget.decoration.copyWith(
        suffixIcon: IconButton(
          key: widget.toggleKey,
          tooltip: label,
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          color: Theme.of(context).hintColor,
          icon: Icon(_visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: _toggle,
        ),
      ),
    );
  }

  void _toggle() => setState(() => _visible = !_visible);
}
