/// Ventas guardadas en el equipo y su envío (#3957) — réplica de FSEnvio (factusuper_envio.js):
/// cada venta viaja con su transaccionId (el MISMO de cuando se cobró) a venta_procesar.php; el servidor garantiza que un
/// id produce como mucho UNA factura, así que reintentar es seguro.
///
///   procesada  → 'procesada' + número de factura y avisos
///   rechazada  → 'rechazada' + motivo (definitivo; sale de la cola y NO la frena)
///   error / en_proceso / sin red / 401 → se reintenta después con el MISMO id y la cola SE DETIENE ahí
///                (lo que viene detrás no se adelanta: la cola va en orden, etapa 17)
///
/// ADELANTO de una venta a CRÉDITO (#3957 F2, paso 8 de la web): viaja en la venta guardada (`adelanto`, NO en el paquete)
/// y, apenas el servidor devuelve la factura, se aplica como recibo CxC (adelanto_paso.php → cxc_recibo_aplicar.php de la
/// web) con la fecha de la factura. Sin red se reintenta en el próximo envío; el servidor nunca hace dos recibos para la
/// misma factura. Si el servidor lo rechaza (ej. sin permiso 253), queda el aviso para aplicarlo en Cuentas por Cobrar.
library;

import '../datos/almacen.dart';
import '../datos/conexion.dart';
import 'cajon.dart' show alPuerto;
import 'registro.dart';

/// Tiquete de una factura armado por el servidor para imprimir EN EL EQUIPO (#3957, rutas Bluetooth/Bridge).
const rutaVentaTexto = '/apis/shared/venta/factusuper/venta_texto.php';

/// Manda cada copia (`textos`, o `texto`) como un trabajo a FactuPOS Print del equipo. → '' o el error.
Future<String> imprimirTextos(
  Map<String, dynamic> j,
  String cola,
  String empresa,
  String jobId,
) async {
  if (cola.trim().isEmpty) {
    return 'la estación no tiene número de impresora';
  }
  final textos = [
    for (final t in (j['textos'] as List?) ?? [j['texto']])
      if ('${t ?? ''}'.isNotEmpty) '$t',
  ];
  if (textos.isEmpty) return 'el servidor no devolvió el tiquete';
  for (var i = 0; i < textos.length; i++) {
    final e = await alPuerto(cola, empresa, textos[i], '$jobId-$i');
    if (e.isNotEmpty) return e;
  }
  return '';
}

class ResumenEnvio {
  int procesadas = 0, rechazadas = 0;
  String detenida = '';

  /// Lo que pasó con los adelantos de crédito (aplicados o rechazados), para avisar en la caja.
  final adelantos = <(String, bool)>[]; // (mensaje, error)

  /// Facturas de estaciones Bluetooth/Bridge que se imprimieron (o no) en FactuPOS Print del equipo.
  final impresiones = <(String, bool)>[]; // (mensaje, error)

  /// La cola se detuvo porque NO HAY RED (no llegó al servidor). Solo esto habilita el comprobante provisional
  /// (el corte por tiempo NO: el servidor puede estar facturando e imprimiendo esa venta).
  bool sinRed = false;
}

class Cola {
  final Almacen almacen;
  final String empresa, llave;
  List<Map<String, dynamic>> ventas = [];
  bool _enCurso = false;

  /// MV-113: cada venta enviada queda anotada (lo pone la caja).
  Registro? registro;
  Cola(this.almacen, this.empresa, this.llave);

  /// El servidor dio el código REAL de un cliente creado en el equipo: se cambia en las ventas pendientes.
  Future<void> remapearCliente(String provisional, String real) async {
    var hubo = false;
    for (final v in pendientes) {
      final pq = v['paquete'] as Map<String, dynamic>;
      for (final c in [v['cliente'], pq['cliente'], pq['clienteCompleto']]) {
        if (c is Map && c['codigo'] == provisional) {
          c['codigo'] = real;
          hubo = true;
        }
      }
    }
    if (hubo) await _guardar();
  }

  Future<void> cargar() async {
    final v = await almacen.leerTabla(empresa, 'ventas');
    ventas = v is List ? v.whereType<Map<String, dynamic>>().toList() : [];
    // Se guarda una semana lo terminado.
    final limite = DateTime.now().subtract(const Duration(days: 7));
    ventas.removeWhere(
      (x) =>
          (x['estado'] == 'procesada' || x['estado'] == 'rechazada') &&
          (DateTime.tryParse('${x['fecha']}')?.isBefore(limite) ?? false),
    );
  }

  /// Guardar la cola (tras marcar impresiones hechas fuera de aquí).
  Future<void> guardar() => _guardar();

  Future<void> _guardar() => almacen.guardarTabla(empresa, 'ventas', ventas);

  List<Map<String, dynamic>> get pendientes => ventas
      .where((v) => v['estado'] != 'procesada' && v['estado'] != 'rechazada')
      .toList();

  /// Ventas ya facturadas con un adelanto de crédito que todavía no se aplicó.
  List<Map<String, dynamic>> get adelantosPendientes => ventas
      .where(
        (v) =>
            v['estado'] == 'procesada' &&
            v['adelanto'] is Map &&
            (v['adelanto'] as Map)['recibo'] == null &&
            (v['adelanto'] as Map)['final'] != true,
      )
      .toList();

  /// Se guarda ANTES de enviar: si no hay internet, la venta no se pierde.
  Future<void> agregar(
    Map<String, dynamic> paquete, {
    Map<String, dynamic>? adelanto,
  }) async {
    if (ventas.any((v) => v['transaccionId'] == paquete['transaccionId']))
      throw StateError('La venta ya estaba guardada');
    ventas.add({
      'transaccionId': paquete['transaccionId'],
      'idProceso': (paquete['documento'] as Map)['idProceso'],
      'estado': 'pendiente',
      'fecha': paquete['cobradoEn'],
      'total': paquete['total'],
      if ((paquete['moneda'] ?? 'CRC') != 'CRC') 'moneda': paquete['moneda'],
      'cliente': paquete['cliente'],
      'lineas': (paquete['lineas'] as List).length,
      'intentos': 0,
      'paquete': paquete,
      if (adelanto != null) 'adelanto': adelanto,
    });
    await _guardar();
  }

  /// Envía lo pendiente, una por una, en el orden en que se cobró.
  Future<ResumenEnvio> enviar() async {
    final r = ResumenEnvio();
    if (_enCurso) return r;
    _enCurso = true;
    try {
      final cola = pendientes
        ..sort((a, b) => '${a['fecha']}'.compareTo('${b['fecha']}'));
      for (final v in cola) {
        final paquete = v['paquete'] as Map<String, dynamic>;
        // La venta de un cliente creado en el equipo espera a que el servidor lo cree (la cola va en orden).
        final cli = '${(paquete['cliente'] as Map?)?['codigo'] ?? ''}';
        if (cli.startsWith('N-')) {
          v['error'] = {
            'codigo': 'ALTA_PENDIENTE',
            'mensaje': 'Espera a que el servidor cree su cliente',
          };
          r.detenida =
              'La cola espera por la venta ${v['idProceso']}: espera a que el servidor cree su cliente $cli';
          break;
        }
        final con = Conexion(
          llave: llave,
          cajero: '${paquete['usuario'] ?? ''}',
        );
        Map<String, dynamic> d;
        try {
          d = await con.post(
            'venta_procesar.php',
            paquete,
            espera: const Duration(seconds: 90),
          );
        } on ErrorConexion catch (e) {
          r.detenida = e.sinInternet
              ? 'Sin internet: las ventas quedan guardadas y salen solas cuando vuelva'
              : e.mensaje;
          r.sinRed = e.sinInternet && e.motivo != 'tiempo';
          break;
        } finally {
          con.cerrar();
        }
        v['intentos'] = (v['intentos'] as num? ?? 0) + 1;
        v['ultimoEnvio'] = DateTime.now().toIso8601String();
        final estado = '${d['estado'] ?? ''}';
        if (estado.isEmpty) {
          r.detenida = 'El servidor no respondió bien';
          break;
        }
        v['estado'] = estado;
        if (estado == 'procesada') {
          v['factura'] = d['factura'];
          v['avisos'] = d['avisos'] ?? [];
          v['repetida'] = d['repetida'] == true;
          // Ruta 2/3 (Bluetooth / Bridge): el servidor no alcanza la impresora → la imprime el equipo (#3957).
          final imp = d['impresion'];
          if (imp is Map && imp['enEquipo'] == true && v['repetida'] != true) {
            v['imprimirEnEquipo'] = true;
          }
          v.remove('error');
          r.procesadas++;
        } else if (estado == 'rechazada') {
          v['error'] = {
            'codigo': d['codigo'] ?? '',
            'mensaje': d['motivo'] ?? d['mensaje'] ?? 'Rechazada',
          };
          r.rechazadas++;
        } else {
          v['error'] = {
            'codigo': d['codigo'] ?? '',
            'mensaje': d['mensaje'] ?? estado,
          };
          await _guardar();
          r.detenida =
              'El servidor no terminó la venta ${v['idProceso']}: ${(v['error'] as Map)['mensaje']}';
          break;
        }
        await _guardar();
        await registro?.anotar(
          idProceso: '${v['idProceso']}',
          tipo: 'venta',
          estado: estado == 'procesada' ? 'procesado' : 'rechazado',
          resultado: estado == 'procesada'
              ? 'Factura ${(v['factura'] as Map?)?['numero'] ?? ''}'
              : '',
          error: estado == 'procesada'
              ? ''
              : '${(v['error'] as Map?)?['mensaje'] ?? ''}',
          intentos: (v['intentos'] as num).toInt(),
        );
      }
      if (!r.sinRed) {
        for (final v in impresionesPendientes) {
          if (!await _imprimirEnEquipo(v, r))
            break; // sin red: en el próximo envío
        }
        for (final v in adelantosPendientes) {
          if (!await _aplicarAdelanto(v, r))
            break; // sin red: el resto, en el próximo envío
        }
      }
    } finally {
      _enCurso = false;
    }
    return r;
  }

  /// Facturas ya hechas que todavía tiene que imprimir el equipo (estación Bluetooth/Bridge).
  List<Map<String, dynamic>> get impresionesPendientes => [
    for (final v in ventas)
      if (v['imprimirEnEquipo'] == true && v['estado'] == 'procesada') v,
  ];

  /// Pide al servidor el tiquete de la factura (venta_texto.php = el texto de la web para Bluetooth) y lo manda a
  /// FactuPOS Print de este equipo, en la cola con el número de impresora de la estación. Una hoja por copia.
  /// → false solo si no hubo red (queda pendiente). Si la impresora falla queda el aviso y NO se insiste: la factura
  /// ya existe y se puede reimprimir.
  Future<bool> _imprimirEnEquipo(Map<String, dynamic> v, ResumenEnvio r) async {
    final pq = v['paquete'] as Map<String, dynamic>;
    final imp = (pq['impresion'] as Map?) ?? const {};
    final factura = '${(v['factura'] as Map?)?['numero'] ?? ''}'.trim();
    final con = Conexion(llave: llave, cajero: '${pq['usuario'] ?? ''}');
    String error;
    try {
      final j = await con.post(rutaVentaTexto, {
        'numero': factura,
        'tipo': '${(pq['documento'] as Map?)?['tipoDocumento'] ?? ''}',
        'formato': '${imp['formato'] ?? ''}',
        'ancho': imp['ancho'] ?? 0,
        'copias': imp['copias'] ?? 0,
      }, espera: const Duration(seconds: 30));
      error = j['success'] == true
          ? await imprimirTextos(
              j,
              '${imp['impresora'] ?? ''}',
              empresa,
              'fac-$factura',
            )
          : '${j['error'] ?? 'el servidor no devolvió el tiquete'}';
    } on ErrorConexion catch (e) {
      if (e.sinInternet) return false;
      error = e.mensaje;
    } finally {
      con.cerrar();
    }
    v.remove('imprimirEnEquipo');
    if (error.isEmpty) {
      r.impresiones.add(('Impresa la factura $factura', false));
    } else {
      v['avisos'] = [
        ...((v['avisos'] as List?) ?? const []),
        'Impresión: $error',
      ];
      r.impresiones.add((
        'No se imprimió la factura $factura: $error. Reimprímala desde Ventas.',
        true,
      ));
    }
    await _guardar();
    return true;
  }

  static const _rutaAdelanto =
      '/apis/shared/venta/factusuper/adelanto_paso.php';

  /// Aplica el adelanto de una venta ya facturada. → false si no hubo red (se reintenta después).
  Future<bool> _aplicarAdelanto(Map<String, dynamic> v, ResumenEnvio r) async {
    final ad = v['adelanto'] as Map;
    final pq = v['paquete'] as Map<String, dynamic>;
    final factura = '${(v['factura'] as Map?)?['numero'] ?? ''}'.trim();
    if (factura.isEmpty) return true;
    final corto = factura.length > 10
        ? factura.substring(factura.length - 10)
        : factura;
    void rechazo(String e) {
      ad['error'] = e;
      ad['final'] = true;
      v['avisos'] = [
        ...((v['avisos'] as List?) ?? const []),
        'Adelanto NO aplicado: $e. Aplíquelo en Cuentas por Cobrar.',
      ];
      r.adelantos.add((
        'La factura $corto se hizo, pero el adelanto NO se aplicó: $e. Aplíquelo en Cuentas por Cobrar.',
        true,
      ));
    }

    final con = Conexion(llave: llave, cajero: '${pq['usuario'] ?? ''}');
    try {
      final p = await con.post('$_rutaAdelanto?paso=preparar', {
        'factura': factura,
      });
      if (p['success'] != true) {
        rechazo('${p['error'] ?? 'el servidor no encontró la factura'}');
      } else if ('${p['recibo'] ?? ''}'.isNotEmpty) {
        ad['recibo'] = '${p['recibo']}';
      } else {
        final j = await con.post('$_rutaAdelanto?paso=aplicar', {
          'cliente': p['cliente'],
          'moneda': 'CRC',
          'tipo_recibo': '01',
          'fecha': p['fecha'],
          'cuenta_contable': ad['cuenta'],
          'referencia': ad['comprobante'],
          'detalle': ad['detalle'],
          'tipo_cambio_contable': 1,
          'cajero': pq['usuario'],
          'documentos': [
            {'numero': factura, 'monto': ad['monto']},
          ],
        }, espera: const Duration(seconds: 60));
        if (j['success'] == true) {
          final recibo = '${j['recibo'] ?? j['numero'] ?? ''}';
          ad['recibo'] = recibo;
          ad.remove('error');
          r.adelantos.add((
            'Adelanto aplicado a la factura $corto${recibo.isEmpty ? '' : ' · Recibo ${recibo.length > 6 ? recibo.substring(recibo.length - 6) : recibo}'}',
            false,
          ));
          if (pq['imprimir'] != false &&
              j['repetido'] != true &&
              recibo.isNotEmpty) {
            try {
              await con.post('$_rutaAdelanto?paso=imprimir', {
                'recibo': recibo,
              });
            } catch (_) {} // el recibo quedó; el papel se reimprime desde CxC
          }
        } else {
          rechazo('${j['error'] ?? 'el servidor no lo aceptó'}');
        }
      }
    } on ErrorConexion {
      return false;
    } finally {
      con.cerrar();
    }
    await _guardar();
    await registro?.anotar(
      idProceso:
          '${v['idProceso']}-ADE', // su propio renglón: no pisa el de la venta
      tipo: 'adelanto',
      estado: ad['recibo'] != null ? 'procesado' : 'rechazado',
      resultado: ad['recibo'] != null ? 'Recibo ${ad['recibo']}' : '',
      error: '${ad['error'] ?? ''}',
      intentos: 1,
    );
    return true;
  }
}
