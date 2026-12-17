// Comprueba desde GitHub que la app lee de verdad los canales de los podcasts (la
// descarga cortada, el canal a medias) y que la revisión mensual encuentra las listas
// de Apple Podcasts. Se lanza con "[investigacion] prueba=podcasts".
//
// El informe sale en claro: solo lleva cifras, símbolos de valores e identificadores;
// ningún título ni texto de ningún episodio.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/noticias/podcasts.dart';

String _dia(DateTime d) => d.toUtc().toIso8601String().substring(0, 10);

/// Cuenta los bytes que le llegan (para medir cuánto ocupa un texto sin guardarlo).
class _Contador implements Sink<List<int>> {
  int n = 0;
  @override
  void add(List<int> data) => n += data.length;
  @override
  void close() {}
}

void main() {
  test('podcasts de verdad', () async {
    final cliente = http.Client();
    final ahora = DateTime.now();

    // 1) Cada canal por separado: cuánto baja y cuántos episodios entiende
    var bien = 0, cortados = 0, sinRecientes = 0;
    for (final p in podcasts) {
      final t = DateTime.now();
      try {
        final r = await leerPodcast(p, cliente: cliente);
        final ms = DateTime.now().difference(t).inMilliseconds;
        final recientes =
            r.episodios.where((e) => ahora.difference(e.fecha).inDays < Escucha.diasRecientes).length;
        final conValores = r.episodios.where((e) => e.valores.isNotEmpty).length;
        final conNotas = r.episodios.where((e) => e.notas.isNotEmpty).length;
        final fechas = [for (final e in r.episodios) e.fecha]..sort();
        final motivo =
            motivoParaNoSeguir(r.episodios, ahora, idioma: idiomaDePodcast(r.idioma, p.idioma));
        if (r.bytes >= 120 * 1024) cortados++;
        if (recientes == 0) sinRecientes++;
        bien++;
        print('OK    ${p.id.padRight(24)} ${r.bytes.toString().padLeft(7)} bytes · '
            '${r.episodios.length.toString().padLeft(2)} episodios '
            '(${recientes.toString().padLeft(2)} de ${Escucha.diasRecientes} días, '
            '$conValores con valores, $conNotas con notas) · idioma «${r.idioma}» · $ms ms · '
            'etag ${r.etag != null ? 'sí' : 'no'} · '
            '${fechas.isEmpty ? 'SIN FECHAS' : '${_dia(fechas.first)} → ${_dia(fechas.last)}'} · '
            'diario ${publicaADiario(r.episodios, ahora) ? 'sí' : 'no'} (lista: ${p.diario ? 'sí' : 'no'}) · '
            'si fuera nuevo: ${motivo ?? 'lo seguiría'}');
      } catch (e) {
        final txt = '$e';
        print('FALLA ${p.id.padRight(24)} ${txt.length > 120 ? txt.substring(0, 120) : txt}');
      }
    }
    print('CANALES: $bien de ${podcasts.length} leídos; $cortados cortados al llegar al tope; '
        '$sinRecientes sin episodios de los últimos ${Escucha.diasRecientes} días');

    // 2) El ciclo entero, como en el móvil: varias pasadas hasta leerlos todos
    final al = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
    final escucha = Escucha(al);
    for (var k = 0; k < 5; k++) {
      final t = DateTime.now();
      final r = await escucha.ciclo(ahora: ahora, cliente: cliente);
      print('PASADA ${k + 1}: ${r.leidos} leídos, ${r.fallados} fallados, ${r.nuevos.length} episodios '
          'nuevos (${r.nuevos.where((e) => e.valores.isNotEmpty).length} nombran valores), '
          '${DateTime.now().difference(t).inMilliseconds} ms');
    }
    final j = al.leerJson('podcasts')!;
    final guardados = Escucha.episodiosDe(j);
    print('GUARDADO: ${guardados.length} episodios, ${(j['sucesos'] as List).length} menciones '
        'apuntadas para medir, ${File('${al.ruta}/podcasts.json').lengthSync()} bytes en el móvil');
    print('MÁS NOMBRADOS ESTA SEMANA: '
        '${Escucha.masNombrados(guardados, ahora).take(20).map((e) => '${e.key} ${e.value}').join(', ')}');
    final errores = [
      for (final e in (j['canales'] as Map).entries)
        if ((e.value as Map)['error'] != null) '${e.key}: ${(e.value as Map)['error']}'
    ];
    print('CANALES CON ERROR EN EL CICLO: ${errores.isEmpty ? 'ninguno' : errores.join(' | ')}');
    // Una segunda lectura enseguida no debe traer nada nuevo
    final repetida = await escucha.ciclo(ahora: ahora.add(const Duration(hours: 13)), cliente: cliente);
    final sinCambios = (al.leerJson('podcasts')!['canales'] as Map)
        .values
        .where((x) => (x as Map)['sinCambios'] == true)
        .length;
    print('TRECE HORAS DESPUÉS (misma red): ${repetida.leidos} leídos, '
        '${repetida.nuevos.length} episodios nuevos, $sinCambios contestaron «sin cambios» '
        'sin enviar nada');

    // 2 bis) Lo que viaja por la red en una lectura: los bytes (comprimidos) que hacen
    //        falta para llegar al tope de 120 KB de texto
    final crudo = HttpClient()..autoUncompress = false;
    var totalRed = 0, totalTexto = 0, medidos = 0, sinComprimir = 0, mayor = 0;
    for (final p in podcasts) {
      try {
        final pet = await crudo.getUrl(Uri.parse(p.url)).timeout(const Duration(seconds: 15));
        pet.headers.set('User-Agent', 'SimuladorIBEX/0.7 (Android; lector de podcasts)');
        pet.headers.set('Accept-Encoding', 'gzip');
        final resp = await pet.close().timeout(const Duration(seconds: 15));
        final gz = (resp.headers.value('content-encoding') ?? '').contains('gzip');
        final cuenta = _Contador();
        final deco = gz ? gzip.decoder.startChunkedConversion(cuenta) : null;
        var red = 0, texto = 0;
        await for (final trozo in resp.timeout(const Duration(seconds: 20))) {
          red += trozo.length;
          if (deco != null) {
            deco.add(trozo);
            texto = cuenta.n;
          } else {
            texto += trozo.length;
          }
          if (texto >= 120 * 1024) break;
        }
        if (!gz) sinComprimir++;
        totalRed += red;
        totalTexto += texto;
        if (red > mayor) mayor = red;
        medidos++;
      } catch (e) {
        final txt = '$e';
        print('DATOS, no medido ${p.id}: ${txt.length > 100 ? txt.substring(0, 100) : txt}');
      }
    }
    crudo.close(force: true);
    print('DATOS POR LA RED: $medidos lecturas · ${(totalRed / 1024).round()} KB por la red para '
        '${(totalTexto / 1024).round()} KB de texto · media '
        '${medidos == 0 ? 0 : (totalRed / 1024 / medidos).round()} KB por lectura · la mayor '
        '${(mayor / 1024).round()} KB · $sinComprimir canales sin comprimir');

    // 3) La revisión mensual, ya (en un almacén aparte y sin la lista de la app, para
    //    que solo lea los que encuentre)
    final al2 = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
    final revisor = Escucha(al2);
    var pasadas = 0;
    var hallados = 0;
    String? resumen;
    while (resumen == null && pasadas < 14) {
      final r = await revisor.ciclo(
          ahora: ahora, cliente: cliente, lista: const [], revisarYa: pasadas == 0);
      pasadas++;
      hallados += r.descubiertos.length;
      resumen = r.revision;
      final enCurso = (al2.leerJson('podcasts')!['revisionEnCurso'] as Map?)?['cola'] as List?;
      print('REVISIÓN, pasada $pasadas: ${r.descubiertos.length} nuevos '
          '(${r.descubiertos.map((p) => '${p.id} ${p.idioma}${p.diario ? ' diario' : ''}').join(', ')}), '
          'quedan ${enCurso?.length ?? 0} por mirar');
      // De cada uno que empieza a seguir: por qué pasa (cifras y símbolos, sin títulos)
      for (final p in r.descubiertos) {
        try {
          final l = await leerPodcast(p, cliente: cliente);
          final recientes = l.episodios.where((e) => ahora.difference(e.fecha).inDays < 30).toList();
          final cuenta = <String, int>{};
          for (final e in recientes) {
            for (final s in e.valores) {
              cuenta[s] = (cuenta[s] ?? 0) + 1;
            }
          }
          final orden = cuenta.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          print('   ${p.id}: ${recientes.length} episodios en 30 días, '
              '${recientes.where((e) => e.valores.isNotEmpty).length} nombran valores, '
              '${cuenta.length} valores distintos: '
              '${orden.take(8).map((e) => '${e.key} ${e.value}').join(', ')}');
        } catch (e) {
          print('   ${p.id}: no se pudo volver a leer');
        }
      }
    }
    final j2 = al2.leerJson('podcasts')!;
    print('REVISIÓN: ${resumen == null ? 'SIN TERMINAR' : 'terminada'} en $pasadas pasadas; '
        '$hallados podcasts nuevos; ${(j2['descartados'] as Map).length} descartados; '
        'error: ${j2['revisionError'] ?? 'ninguno'}');
    // Del resumen solo las cifras (los nombres de los podcasts hallados no se publican)
    final cifras = RegExp(r'he mirado (\d+)').firstMatch(resumen ?? '')?.group(1);
    final demas = RegExp(r'Los demás: (.*)$').firstMatch(resumen ?? '')?.group(1);
    print('REVISIÓN: mirados ${cifras ?? '0'}; los demás: ${demas ?? '—'}');
    cliente.close();
  }, timeout: const Timeout(Duration(minutes: 20)));
}
