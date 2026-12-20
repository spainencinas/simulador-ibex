// Exporta el histórico completo, tal y como lo descarga la app, a archivos
// compactos para poder investigar con ellos (predictor de subidas fuertes).
// Se lanza con "[datos]" en el mensaje del commit. Los archivos se cifran
// antes de salir de GitHub: no se publican los datos de Yahoo.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/datos/yahoo.dart';

String _dia(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

String _n(double x) => x.toStringAsPrecision(7);

void main() {
  test('exportar históricos', () async {
    final dir = Directory(Platform.environment['SALIDA'] ?? '${Directory.systemTemp.path}/datos');
    dir.createSync(recursive: true);
    final extra = [
      '^IBEX', '^NDX', 'EURUSD=X', '^GSPC', '^VIX', '^STOXX50E',
      // Para el repaso de escenarios: petróleo, tipos de interés, oro, gas, dólar
      'BZ=F', 'CL=F', '^TNX', '^IRX', 'GC=F', 'NG=F', 'TTF=F', 'DX-Y.NYB',
      // Criptomonedas (por si se añaden)
      'BTC-USD', 'BTC-EUR', 'ETH-USD',
    ];
    final grupos = <String, String>{
      for (final s in ibex35.keys) s: 'ibex35',
      for (final s in mercadoContinuo.keys) s: 'continuo',
      for (final s in nasdaq.keys) s: 'nasdaq',
      for (final s in extra) s: 'indice',
    };
    final lista = StringBuffer('simbolo;nombre;grupo;velas;desde;hasta;dividendos\n');
    var fallos = 0;
    for (final e in grupos.entries) {
      final s = e.key;
      Serie? serie;
      for (var intento = 0; intento < 4 && serie == null; intento++) {
        try {
          serie = await descargarSerie(s, completo: true);
        } catch (err) {
          print('  reintento $s: $err');
          await Future<void>.delayed(Duration(seconds: 2 + intento * 3));
        }
      }
      if (serie == null || serie.velas.isEmpty) {
        fallos++;
        print('SIN DATOS $s');
        continue;
      }
      final nombre = s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');
      final b = StringBuffer();
      for (final v in serie.velas) {
        b.writeln('${_dia(v.fecha)},${_n(v.apertura)},${_n(v.maximo)},${_n(v.minimo)},'
            '${_n(v.cierre)},${v.volumen.toStringAsFixed(0)}');
      }
      File('${dir.path}/$nombre.csv').writeAsStringSync(b.toString());
      final d = StringBuffer();
      for (final x in serie.dividendos) {
        d.writeln('${_dia(x.fecha)},${_n(x.importe)}');
      }
      File('${dir.path}/$nombre.div').writeAsStringSync(d.toString());
      File('${dir.path}/$nombre.spl')
          .writeAsStringSync(serie.splits.map(_dia).join('\n'));
      lista.writeln('$s;${nombreDe(s)};${e.value};${serie.velas.length};'
          '${_dia(serie.velas.first.fecha)};${_dia(serie.velas.last.fecha)};${serie.dividendos.length}');
      print('$s: ${serie.velas.length} velas ${_dia(serie.velas.first.fecha)}-${_dia(serie.velas.last.fecha)} '
          'div ${serie.dividendos.length} splits ${serie.splits.length}');
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    File('${dir.path}/valores.csv').writeAsStringSync(lista.toString());
    print('EXPORTADOS ${grupos.length - fallos} de ${grupos.length} (hora ${DateTime.now().toUtc()} UTC)');
    expect(fallos < grupos.length ~/ 2, isTrue);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
