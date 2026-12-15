// Comprueba desde GitHub qué fuentes de noticias responden y qué entiende de
// ellas el vigilante. (Desde el móvil pueden responder otras: algunas webs
// bloquean a los servidores.) Se lanza con "[investigacion] prueba=fuentes".
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/noticias/fuentes.dart';
import 'package:simulador_ibex/noticias/vigilante.dart';

void main() {
  test('fuentes de noticias', () async {
    final cliente = http.Client();
    var bien = 0, total = 0, conHecho = 0;
    final porTipo = <String, int>{};
    for (final f in fuentes) {
      final t = DateTime.now();
      try {
        final r = await leerFuente(f, cliente: cliente, maximo: 100);
        final l = r.titulares;
        final ms = DateTime.now().difference(t).inMilliseconds;
        final fechas = [for (final x in l) if (x.fecha != null) x.fecha!]..sort();
        print('OK   ${f.id}: ${l.length} titulares, $ms ms, etag ${r.etag != null} mod ${r.modificado != null}, '
            'fechas ${fechas.isEmpty ? 'SIN FECHA' : '${fechas.first.toUtc()} → ${fechas.last.toUtc()}'}');
        var mostrados = 0;
        for (final x in l) {
          total++;
          final h = Vigilante.propio
              .analizar(x.titulo, resumen: x.resumen, idioma: x.idioma, economica: x.economica)
              .where((h) => h.tipo != 'mencion' && h.via != 'macro')
              .toList();
          if (h.isEmpty) continue;
          conHecho++;
          for (final y in h) {
            porTipo[y.tipo] = (porTipo[y.tipo] ?? 0) + 1;
          }
          if (mostrados++ < (f.oficial ? 12 : 5)) {
            print('       · ${x.titulo.length > 150 ? x.titulo.substring(0, 150) : x.titulo}');
            print('           → ${h.take(4).map((y) => '${nombreDe(y.simbolo)} ${y.signo > 0 ? '+' : y.signo < 0 ? '−' : '?'} ${y.tipo}${y.ya ? ' (ya)' : ''}').join('; ')}');
          }
        }
        if (l.isNotEmpty) bien++;
      } catch (e) {
        final txt = '$e';
        print('FALLA ${f.id}: ${txt.length > 150 ? txt.substring(0, 150) : txt} ${f.url}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    cliente.close();
    print('RESPONDEN $bien de ${fuentes.length} · $total titulares · $conHecho con algún hecho');
    final tipos = porTipo.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    print('TIPOS: ${tipos.map((e) => '${e.key} ${e.value}').join(', ')}');
    expect(bien > 10, isTrue);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
