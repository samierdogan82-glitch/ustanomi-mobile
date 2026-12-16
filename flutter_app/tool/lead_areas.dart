// Run from flutter_app to keep server validation aligned with the form.
import 'dart:convert';
import 'dart:io';

import 'package:ustanomi_flutter/core/areas.dart';

void main() {
  File('../includes/lead-areas.json').writeAsStringSync(
    '${jsonEncode(<String, List<String>>{
          for (final String city in kTurkeyCities) city: districtsOf(city)
        })}\n',
  );
}
