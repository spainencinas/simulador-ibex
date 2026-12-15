// Enseña cómo vienen los canales de la CNMV (para saber interpretarlos).
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:simulador_ibex/noticias/fuentes.dart';

void main() {
  test('formato de la CNMV', () async {
    for (final u in [
      'https://www.cnmv.es/portal/Otra-Informacion-Relevante/RSS.asmx/GetNoticiasCNMV',
      'https://www.cnmv.es/portal/informacion-privilegiada/RSS.asmx/GetNoticiasCNMV',
    ]) {
      final r = await http.get(Uri.parse(u), headers: {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
      }).timeout(const Duration(seconds: 30));
      final t = descodificar(r.bodyBytes);
      print('== $u -> ${r.statusCode}, ${t.length} caracteres, tipo ${r.headers['content-type']}');
      print(t.length > 2600 ? t.substring(0, 2600) : t);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
