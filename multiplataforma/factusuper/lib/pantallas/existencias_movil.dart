// FactuMóvil — EXISTENCIAS POR BODEGA (#3957, dueño 3-dic-2026: «Sí, dale con bodega»).
// Réplica de lo que hace la web:
//   · components/factumovil/busqueda: cada tarjeta muestra «Stock N» de SU bodega y el combo de bodega lista cuánto hay
//     en cada una (apis/factumovil/articulo_stock(_bodegas).php).
//   · modules/factumovil (líneas): chip «st N» o, en rojo, «Falta N» = cantidad − existencia de la bodega de la línea.
//     Se apaga con Opciones › Mostrar en líneas › «Existencias» (clave `falta`, como la web). Servicios: sin chip.
// Servidor: apis/shared/venta/factusuper/articulo_stock.php con `porBodega: true` (vista_articulo_stock_bodega).
// 🔑 La existencia NO se guarda en el equipo (cambia con cada venta): se pide al servidor, vale 60 s y, sin conexión,
//    simplemente no se muestra (la venta sigue igual — la web tampoco frena por existencia al agregar).
part of 'caja.dart';

/// Tras una falla de conexión no se vuelve a pedir hasta que pase este tiempo (las pruebas lo ponen en cero).
@visibleForTesting
Duration existenciasEsperaTrasFalla = const Duration(seconds: 30);

class _Existencias {
  _Existencias(this.llave, this.cajero);
  final String llave;
  final String cajero;

  static const _ruta = '/apis/shared/venta/factusuper/articulo_stock.php';
  static const _vigencia = Duration(seconds: 60);

  final Map<String, Map<String, double>> _bod = {};
  final Map<String, DateTime> _cuando = {};
  final Set<String> _pidiendo = {};
  DateTime? _fallo;

  /// Bodega normalizada: «01» y «1» son la misma.
  static String _b(Object? v) {
    final t = '${v ?? ''}'.trim();
    final n = int.tryParse(t);
    return n == null ? t : '$n';
  }

  /// Existencia de [codigo] en [bodega]; null = todavía no se sabe (o no hay conexión).
  double? de(String codigo, String bodega) {
    final m = _bod[codigo];
    if (m == null) return null;
    return m[_b(bodega)] ?? 0;
  }

  bool _fresco(String c) {
    final t = _cuando[c];
    return t != null && DateTime.now().difference(t) < _vigencia;
  }

  /// Pide al servidor las que faltan o vencieron. → true si trajo algo (para repintar).
  Future<bool> pedir(Iterable<String> codigos) async {
    final f = _fallo;
    if (f != null &&
        DateTime.now().difference(f) < existenciasEsperaTrasFalla) {
      return false;
    }
    final faltan = <String>{
      for (final c in codigos)
        if (c.isNotEmpty && !_pidiendo.contains(c) && !_fresco(c)) c,
    }.toList();
    if (faltan.isEmpty) return false;
    _pidiendo.addAll(faltan);
    final con = Conexion(llave: llave, cajero: cajero);
    var algo = false;
    try {
      for (var i = 0; i < faltan.length; i += 500) {
        final tanda = faltan.sublist(i, (i + 500).clamp(0, faltan.length));
        final j = await con.post(_ruta, {
          'codigos': tanda,
          'porBodega': true,
        }, espera: const Duration(seconds: 8));
        final b = j['bodegas'];
        if (j['success'] != true || b is! Map) break;
        final ahora = DateTime.now();
        for (final c in tanda) {
          final m = <String, double>{};
          final x = b[c];
          if (x is Map) {
            x.forEach((k, v) {
              final n = v is num ? v.toDouble() : double.tryParse('$v');
              if (n != null) m[_b(k)] = n;
            });
          }
          _bod[c] = m;
          _cuando[c] = ahora;
          algo = true;
        }
      }
      _fallo = null;
    } catch (_) {
      _fallo = DateTime.now(); // sin conexión: no se muestra y no se insiste en cada repintado
    } finally {
      _pidiendo.removeAll(faltan);
      con.cerrar();
    }
    return algo;
  }

  /// Después de una venta las existencias cambiaron: la próxima vez se vuelven a pedir.
  void vencer() => _cuando.clear();
}

/// Servicio = no lleva existencia (mismo criterio que la búsqueda: naturaleza 2 o CABYS que empieza en 6-9).
bool _fmEsServicio(String naturaleza, String cabys) =>
    naturaleza.trim() == '2' ||
    (cabys.trim().isNotEmpty && '6789'.contains(cabys.trim().substring(0, 1)));
