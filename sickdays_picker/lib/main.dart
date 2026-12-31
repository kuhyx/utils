import 'package:material_ui/material_ui.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

void main() => runApp(PickerApp(writer: SickDayWriter(SickDays())));
