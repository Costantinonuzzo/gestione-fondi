import 'package:fondi_core/fondi_core.dart';
import 'package:intl/intl.dart';

final _data = DateFormat('d MMM yyyy', 'it_IT');
final _dataBreve = DateFormat('dd/MM/yy', 'it_IT');

String euro(int centesimi) => formattaEuro(centesimi);
String data(DateTime d) => _data.format(d);
String dataBreve(DateTime d) => _dataBreve.format(d);
