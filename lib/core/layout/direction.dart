/// Sides of the screen that follow the app's language: Arabic reads from the
/// right, English from the left. Only for numbers and e-mails, which are laid
/// out left-to-right in both; everything else uses [TextAlign.start].
library;

import 'package:gold_core/gold_core.dart' show Terms;
import 'package:material_ui/material_ui.dart';

TextDirection get appDirection => Terms.english ? TextDirection.ltr : TextDirection.rtl;
TextAlign get startSide => Terms.english ? TextAlign.left : TextAlign.right;
TextAlign get endSide => Terms.english ? TextAlign.right : TextAlign.left;

/// Arrow of «من ← إلى» in the reading direction.
String get towards => Terms.english ? '→' : '←';
